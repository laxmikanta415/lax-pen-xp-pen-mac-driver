import CoreGraphics
import XCTest
@testable import NibInk

final class InkTests: XCTestCase {
    private func line(_ id: Int, x: Double, y: Double, length: Double = 100, tool: InkTool = .pen) -> InkStroke {
        var s = InkStroke(id: id, tool: tool, paint: .solid(.red), width: 4)
        for i in 0...10 { s.append(InkPoint(x: x + length * Double(i) / 10, y: y, pressure: 0.5)) }
        return s
    }

    func testAppendSkipsPointsThatAreTooClose() {
        var s = InkStroke(id: 1, tool: .pen, paint: .solid(.red), width: 4)
        XCTAssertTrue(s.append(InkPoint(x: 0, y: 0, pressure: 0.2)))
        XCTAssertFalse(s.append(InkPoint(x: 0.2, y: 0, pressure: 0.6)))
        XCTAssertEqual(s.points.count, 1)
        XCTAssertEqual(s.points[0].pressure, 0.6, "latest pressure is kept")
        XCTAssertTrue(s.append(InkPoint(x: 1, y: 0, pressure: 0.6)))
    }

    func testUndoRedoAdd() {
        var doc = InkDocument()
        doc.add(line(1, x: 0, y: 0))
        doc.add(line(2, x: 0, y: 50))
        XCTAssertTrue(doc.undo())
        XCTAssertEqual(doc.strokes.map(\.id), [1])
        XCTAssertTrue(doc.redo())
        XCTAssertEqual(doc.strokes.map(\.id), [1, 2])
        doc.add(line(3, x: 0, y: 90))
        XCTAssertFalse(doc.canRedo, "a new stroke clears redo")
    }

    func testEraserGestureUndoesAsOneStepAndRestoresOrder() {
        var doc = InkDocument()
        for (i, y) in [0.0, 50, 100, 150].enumerated() { doc.add(line(i + 1, x: 0, y: y)) }
        doc.beginErase()
        XCTAssertEqual(doc.erase(x: 50, y: 50, radius: 3), [2])
        XCTAssertEqual(doc.erase(x: 50, y: 150, radius: 3), [4])
        XCTAssertEqual(doc.erase(x: 50, y: 0, radius: 3), [1])
        doc.endErase()
        XCTAssertEqual(doc.strokes.map(\.id), [3])
        XCTAssertTrue(doc.undo())
        XCTAssertEqual(doc.strokes.map(\.id), [1, 2, 3, 4], "original order restored")
        XCTAssertTrue(doc.redo())
        XCTAssertEqual(doc.strokes.map(\.id), [3])
    }

    func testEraserMissesStrokesOutOfReach() {
        var doc = InkDocument()
        doc.add(line(1, x: 0, y: 0))
        XCTAssertEqual(doc.erase(x: 50, y: 20, radius: 5), [])
        XCTAssertEqual(doc.erase(x: 50, y: 6, radius: 5), [1], "pen half-width 2 + radius 5 reaches y = 6")
    }

    func testClearUndoes() {
        var doc = InkDocument()
        doc.add(line(1, x: 0, y: 0))
        doc.add(line(2, x: 0, y: 40))
        doc.clear()
        XCTAssertTrue(doc.isEmpty)
        doc.undo()
        XCTAssertEqual(doc.strokes.map(\.id), [1, 2])
    }

    func testOutlineCoversTheStrokeWithPressureWidth() {
        let s = line(1, x: 0, y: 0)
        let path = InkGeometry.outline(s.points, base: 8)
        // Pressure 0.5 -> width 8 * (0.25 + 0.375) = 5, so half-width 2.5.
        XCTAssertTrue(path.contains(CGPoint(x: 50, y: 2)))
        XCTAssertFalse(path.contains(CGPoint(x: 50, y: 3)))
        // Round caps extend past the ends.
        XCTAssertTrue(path.contains(CGPoint(x: -2, y: 0)))
        XCTAssertTrue(path.contains(CGPoint(x: 102, y: 0)))
        XCTAssertFalse(path.contains(CGPoint(x: 104, y: 0)))
    }

    func testSinglePointIsADot() {
        let path = InkGeometry.outline([InkPoint(x: 10, y: 10, pressure: 1)], base: 6)
        XCTAssertTrue(path.contains(CGPoint(x: 12.5, y: 10)))
        XCTAssertFalse(path.contains(CGPoint(x: 13.5, y: 10)))
    }

    func testOutlineOfRealHandwritingStaysOneClosedShape() throws {
        // Replays "hello notes 123" from the capture and checks every stroke outline is sane.
        let lines = try Fixtures.lines(Fixtures.confirm, 15823..<99999)
        var current: [InkPoint] = []
        var outlines = 0
        for line in lines where line.tag == "VND" && line.bytes.count >= 10 && line.bytes[1] & 0xF0 == 0xA0 {
            let b = line.bytes
            let pressure = Double(Int(b[6]) | Int(b[7]) << 8) / 8191
            let x = Double(Int(b[2]) | Int(b[3]) << 8) / 33.6, y = -Double(Int(b[4]) | Int(b[5]) << 8) / 33.6
            if pressure > 0 {
                current.append(InkPoint(x: x, y: y, pressure: pressure))
            } else if !current.isEmpty {
                let path = InkGeometry.outline(current, base: 4)
                XCTAssertFalse(path.isEmpty)
                XCTAssertFalse(path.boundingBox.isNull)
                XCTAssertLessThan(path.boundingBox.width, 300, "no stray spikes")
                outlines += 1
                current = []
            }
        }
        XCTAssertEqual(outlines, 12)
    }
}

final class InkShapeAndPaintTests: XCTestCase {
    func testShapesCanBeErasedOnTheirOutlineOnly() {
        let rect = InkStroke(id: 1, tool: .shape, paint: .solid(.blue), width: 4, shape: .rectangle,
                             points: [InkPoint(x: 0, y: 0, pressure: 1), InkPoint(x: 100, y: 60, pressure: 1)])
        XCTAssertTrue(rect.isHit(x: 50, y: 1, radius: 3), "top edge")
        XCTAssertTrue(rect.isHit(x: 99, y: 30, radius: 3), "right edge")
        XCTAssertFalse(rect.isHit(x: 50, y: 30, radius: 3), "inside an outlined rectangle is empty")
        let ellipse = InkStroke(id: 2, tool: .shape, paint: .solid(.blue), width: 4, shape: .ellipse,
                                points: [InkPoint(x: 0, y: 0, pressure: 1), InkPoint(x: 100, y: 100, pressure: 1)])
        XCTAssertTrue(ellipse.isHit(x: 100, y: 50, radius: 3))
        XCTAssertFalse(ellipse.isHit(x: 50, y: 50, radius: 3))
    }

    func testArrowPathHasAHead() {
        let path = InkGeometry.shapePath(.arrow, from: InkPoint(x: 0, y: 0, pressure: 1),
                                         to: InkPoint(x: 100, y: 0, pressure: 1), width: 4)
        // Shaft plus two head lines: the head reaches back and sideways from the tip.
        XCTAssertGreaterThan(path.boundingBoxOfPath.height, 10)
        XCTAssertEqual(path.boundingBoxOfPath.maxX, 100, accuracy: 0.001)
    }

    func testPaintsSurviveSaving() throws {
        let rainbow = InkPaint.gradients[0].paint
        XCTAssertTrue(rainbow.isGradient)
        XCTAssertEqual(rainbow.colors.count, 6)
        let stroke = InkStroke(id: 7, tool: .shape, paint: rainbow, width: 3, shape: .arrow,
                               points: [InkPoint(x: 1, y: 2, pressure: 1), InkPoint(x: 3, y: 4, pressure: 1)])
        let decoded = try JSONDecoder().decode(InkStroke.self, from: JSONEncoder().encode(stroke))
        XCTAssertEqual(decoded, stroke)
        XCTAssertEqual(InkPaint([]).colors, [.black], "an empty paint falls back to black")
        XCTAssertEqual(InkColor.red.hex, "#E52833")
    }
}

final class LensGeometryTests: XCTestCase {
    private let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
    private let image = CGSize(width: 3024, height: 1964)

    func testCropIsCentredOnThePenWithCoreImageOrigin() {
        // 240 pt lens at 2x shows 120 pt = 240 px of the retina capture.
        let rect = LensGeometry.cropRect(point: CGPoint(x: 756, y: 200), screen: screen, imageSize: image, diameter: 240, zoom: 2)
        XCTAssertEqual(rect.width, 240)
        XCTAssertEqual(rect.midX, 1512, accuracy: 0.001)
        // 200 pt from the top is 400 px from the top, so 1564 px from the bottom.
        XCTAssertEqual(rect.midY, 1964 - 400, accuracy: 0.001)
    }

    func testCropStaysInsideTheImageAtCorners() {
        let topLeft = LensGeometry.cropRect(point: .zero, screen: screen, imageSize: image, diameter: 240, zoom: 2)
        XCTAssertEqual(topLeft.minX, 0)
        XCTAssertEqual(topLeft.maxY, 1964, accuracy: 0.001)
        let bottomRight = LensGeometry.cropRect(point: CGPoint(x: 1512, y: 982), screen: screen, imageSize: image, diameter: 240, zoom: 3)
        XCTAssertEqual(bottomRight.maxX, 3024, accuracy: 0.001)
        XCTAssertEqual(bottomRight.minY, 0, accuracy: 0.001)
    }

    func testSecondDisplayOffset() {
        let right = CGRect(x: 1512, y: -200, width: 2560, height: 1440)
        let rect = LensGeometry.cropRect(point: CGPoint(x: 1512 + 1280, y: -200 + 720), screen: right,
                                         imageSize: CGSize(width: 5120, height: 2880), diameter: 240, zoom: 2)
        XCTAssertEqual(rect.midX, 2560, accuracy: 0.001)
        XCTAssertEqual(rect.midY, 1440, accuracy: 0.001)
    }
}
