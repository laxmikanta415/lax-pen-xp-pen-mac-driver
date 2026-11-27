import XCTest
@testable import NibDriver

final class PipelineTests: XCTestCase {
    private let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)

    private func pipeline(_ settings: DriverSettings = DriverSettings()) -> PenPipeline {
        PenPipeline(settings: settings, mapper: AreaMapper(screen: screen, keepAspectRatio: true))
    }

    // MARK: tip detection

    func testTipUsesHysteresis() {
        var p = pipeline()
        let pressures = [0, 30, 45, 30, 21, 20, 30, 39, 40]
        let down = pressures.enumerated().map { i, pressure in
            p.process(PenSample(x: 1000, y: 1000, pressure: pressure), at: Double(i) * 0.004).tipDown
        }
        // Down at 45 (press level 40), stays down through 30 and 21, up at 20 (release level),
        // stays up until 40 again.
        XCTAssertEqual(down, [false, false, true, true, true, false, false, false, true])
    }

    func testFeatherLightTouchStillGivesVisiblePressure() {
        var p = pipeline()
        let frame = p.process(PenSample(x: 1000, y: 1000, pressure: 40), at: 0)
        XCTAssertTrue(frame.tipDown)
        XCTAssertGreaterThanOrEqual(frame.pressure, DriverSettings().minimumPressureWhileDown)
    }

    // MARK: pressure curve

    func testPressureCurve() {
        let s = DriverSettings()
        XCTAssertEqual(s.tipReleaseThreshold, 20)
        XCTAssertEqual(PenPipeline.curve(raw: s.tipReleaseThreshold, settings: s), 0)
        XCTAssertEqual(PenPipeline.curve(raw: Int(0.8 * 8191), settings: s), 1, accuracy: 0.001)
        XCTAssertEqual(PenPipeline.curve(raw: 8191, settings: s), 1)
        // Soft curve: the measured light-tap peak (about 8%) gives a clearly visible line.
        XCTAssertGreaterThan(PenPipeline.curve(raw: 650, settings: s), 0.2)
        // Measured handwriting median (44%) lands in the upper middle, leaving room to press harder.
        let median = PenPipeline.curve(raw: 3632, settings: s)
        XCTAssertTrue((0.6...0.8).contains(median), "got \(median)")
        // Monotonic.
        var previous = -1.0
        for raw in stride(from: 0, through: 8191, by: 64) {
            let value = PenPipeline.curve(raw: raw, settings: s)
            XCTAssertGreaterThanOrEqual(value, previous)
            previous = value
        }
    }

    // MARK: side-button guard

    func testSideButtonPressedWhileDrawingIsIgnored() {
        var p = pipeline()
        _ = p.process(PenSample(x: 0, y: 0, pressure: 3000), at: 0)
        let accidental = p.process(PenSample(x: 0, y: 0, pressure: 7000, lowerButton: true), at: 0.004)
        XCTAssertFalse(accidental.lowerButton)
        // Still ignored after lifting, until the button is released and pressed again.
        let lifted = p.process(PenSample(x: 0, y: 0, pressure: 0, lowerButton: true), at: 0.008)
        XCTAssertFalse(lifted.lowerButton)
        _ = p.process(PenSample(x: 0, y: 0, pressure: 0), at: 0.012)
        let intended = p.process(PenSample(x: 0, y: 0, pressure: 0, lowerButton: true), at: 0.016)
        XCTAssertTrue(intended.lowerButton)
    }

    func testSideButtonPressedWhileHoveringStaysActiveWhenTouching() {
        var p = pipeline()
        _ = p.process(PenSample(x: 0, y: 0, pressure: 0, upperButton: true), at: 0)
        let touching = p.process(PenSample(x: 0, y: 0, pressure: 2000, upperButton: true), at: 0.004)
        XCTAssertTrue(touching.upperButton)
    }

    func testGuardCanBeTurnedOff() {
        var settings = DriverSettings()
        settings.ignoreSideButtonsWhileDrawing = false
        var p = pipeline(settings)
        _ = p.process(PenSample(x: 0, y: 0, pressure: 3000), at: 0)
        XCTAssertTrue(p.process(PenSample(x: 0, y: 0, pressure: 3000, lowerButton: true), at: 0.004).lowerButton)
    }

    // MARK: mapping

    func testMappingWithoutAspectLockHitsScreenCorners() {
        let m = AreaMapper(screen: screen, keepAspectRatio: false)
        XCTAssertEqual(m.map(x: 0, y: 0), CGPoint(x: 0, y: 0))
        XCTAssertEqual(m.map(x: 50800, y: 31750), CGPoint(x: 1511, y: 981))
        XCTAssertEqual(m.map(x: -100, y: 99999), CGPoint(x: 0, y: 981))
    }

    func testAspectLockTrimsTheWiderSide() {
        // Tablet is 1.6:1, this screen is about 1.54:1, so the tablet is trimmed left and right.
        let m = AreaMapper(screen: screen, keepAspectRatio: true)
        XCTAssertEqual(m.tabletArea.height, 31750)
        XCTAssertEqual(m.tabletArea.width / m.tabletArea.height, 1512.0 / 982.0, accuracy: 0.0001)
        XCTAssertEqual(m.tabletArea.midX, 25400, accuracy: 0.5)
        // Secondary display to the right of the main one.
        let right = AreaMapper(screen: CGRect(x: 1512, y: -200, width: 2560, height: 1440), keepAspectRatio: true)
        XCTAssertEqual(right.map(x: 0, y: 0).y, -200)
        XCTAssertEqual(right.tabletArea.width, 50800)
    }

    // MARK: smoothing

    func testOneEuroRemovesJitterAtRest() {
        // Measured jitter holding still: about +-6 units around a point.
        var filter = OneEuroFilter(minCutoff: 8, beta: 0.005)
        var outputs: [Double] = []
        for i in 0..<520 {
            let noise = Double((i * 7919) % 13) - 6
            outputs.append(filter.filter(SIMD2(10000 + noise, 0), at: Double(i) / 260).x)
        }
        let settled = outputs.suffix(400)
        let spread = settled.max()! - settled.min()!
        XCTAssertLessThan(spread, 6, "raw spread is 12 units")
    }

    func testOneEuroHasLittleLagWhenWritingFast() {
        // 61 mm/s (measured 90th percentile handwriting speed) = about 12,200 units/s.
        var filter = OneEuroFilter(minCutoff: 8, beta: 0.005)
        let speed = 61 / 25.4 * DecoV2.unitsPerInch
        var lag = 0.0
        for i in 0..<130 {
            let t = Double(i) / 260
            lag = speed * t - filter.filter(SIMD2(speed * t, 0), at: t).x
        }
        // Lag in tablet units after half a second, converted to millimetres.
        let lagMM = lag / DecoV2.unitsPerInch * 25.4
        XCTAssertLessThan(lagMM, 0.5, "lag \(lagMM) mm")
    }

    func testSmoothingStrengthMapsToCutoff() {
        var s = DriverSettings()
        s.smoothing = 0
        XCTAssertEqual(s.positionMinCutoff, 1000)
        s.smoothing = 1
        XCTAssertEqual(s.positionMinCutoff, 2, accuracy: 0.0001)
        s.smoothing = 0.5
        XCTAssertEqual(s.positionMinCutoff, 7.75, accuracy: 0.01)
    }

    func testLeftHandedFlipsPositionAndTilt() {
        var settings = DriverSettings()
        settings.leftHanded = true
        settings.smoothing = 0
        var p = pipeline(settings)
        let frame = p.process(PenSample(x: 0, y: 0, pressure: 0, tiltX: 20, tiltY: -30), at: 0)
        XCTAssertEqual(frame.tabletX, Double(DecoV2.maxX))
        XCTAssertEqual(frame.tabletY, Double(DecoV2.maxY))
        XCTAssertEqual(frame.tiltX, -20.0 / 60, accuracy: 0.0001)
        XCTAssertEqual(frame.tiltY, 30.0 / 60, accuracy: 0.0001)
    }

    func testSettingsChangeAppliesWithoutBreakingTheStroke() {
        var p = pipeline()
        XCTAssertTrue(p.process(PenSample(x: 0, y: 0, pressure: 3000), at: 0).tipDown)
        var softer = DriverSettings()
        softer.pressureCurve = 1.5
        p.update(settings: softer, mapper: p.mapper)
        let frame = p.process(PenSample(x: 0, y: 0, pressure: 3000), at: 0.004)
        XCTAssertTrue(frame.tipDown)
        XCTAssertEqual(p.settings.pressureCurve, 1.5)
    }

    // MARK: replays of real recordings

    func testLightTapsAreAllDetected() throws {
        // Step 3: five feather-light taps.
        let strokes = Fixtures.strokes(try Fixtures.lines(Fixtures.guided, 9218..<10862))
        XCTAssertEqual(strokes.count, 5)
    }

    func testHandwritingKeepsEveryStrokeSeparate() throws {
        // Step E: "hello notes 123", 12 strokes with pen lifts as short as 46 ms.
        let strokes = Fixtures.strokes(try Fixtures.lines(Fixtures.confirm, 15823..<99999))
        XCTAssertEqual(strokes.count, 12)
    }

    func testHardPressReachesFullPressure() throws {
        // Step 4.
        let strokes = Fixtures.strokes(try Fixtures.lines(Fixtures.guided, 10862..<12474))
        XCTAssertEqual(strokes.count, 1)
        XCTAssertEqual(strokes[0].map(\.pressure).max()!, 1, accuracy: 0.001)
    }

    func testAccidentalGripPressesDuringStrokesAreIgnored() throws {
        // Step 5: the grip pressed the side buttons during hard strokes.
        let strokes = Fixtures.strokes(try Fixtures.lines(Fixtures.guided, 12474..<21617))
        let pressedDuringStroke = strokes.flatMap { $0 }.filter { $0.lowerButton || $0.upperButton }
        XCTAssertTrue(pressedDuringStroke.isEmpty, "\(pressedDuringStroke.count) frames with a side button active")
    }
}
