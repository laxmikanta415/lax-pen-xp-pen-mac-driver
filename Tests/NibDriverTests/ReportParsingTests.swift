import XCTest
@testable import NibDriver

final class ReportParsingTests: XCTestCase {
    private func bytes(_ hex: String) -> [UInt8] {
        hex.split(separator: " ").map { UInt8($0, radix: 16)! }
    }

    func testVendorPenReport() {
        // Real report: hover with upper button, tilt +11 / -2 (signed byte fe).
        let report = DecoV2.parse(bytes("02 a4 f2 61 d1 39 00 00 0b fe 00 00"))
        XCTAssertEqual(report, .pen(PenSample(x: 0x61F2, y: 0x39D1, pressure: 0, tiltX: 11, tiltY: -2,
                                              tipBit: false, lowerButton: false, upperButton: true)))
    }

    func testVendorPenReportWithPressureAndLowerButton() {
        guard case let .pen(sample) = DecoV2.parse(bytes("02 a3 70 c6 06 7c ff 1f 00 00 00 00")) else {
            return XCTFail("expected pen report")
        }
        XCTAssertEqual(sample.x, 50800)
        XCTAssertEqual(sample.y, 31750)
        XCTAssertEqual(sample.pressure, 8191)
        XCTAssertTrue(sample.tipBit)
        XCTAssertTrue(sample.lowerButton)
        XCTAssertFalse(sample.upperButton)
    }

    func testPenLeftKeysAndAck() {
        XCTAssertEqual(DecoV2.parse(bytes("02 c0 00 00 00 00 00 00 00 00 00 00")), .penLeft)
        XCTAssertEqual(DecoV2.parse(bytes("02 f0 03 00 00 00 00 00 00 00 00 00")), .keys(0x03))
        XCTAssertEqual(DecoV2.parse(bytes("02 f0 00 00 00 00 00 00 00 00 00 00")), .keys(0))
        XCTAssertEqual(DecoV2.parse(bytes("02 b1 04 00 00 00 00 00 0b 18 00 00")), .modeAck(DecoV2.vendorMode))
        XCTAssertEqual(DecoV2.parse(bytes("02 b1 00 00 00 00 00 00 03 04 00 00")), .modeAck(DecoV2.standardMode))
    }

    func testStandardReportIsScaledToVendorUnits() {
        guard case let .standardModePen(sample) = DecoV2.parse(bytes("07 a1 ff 7f ff 7f 00 10 05 fb")) else {
            return XCTFail("expected standard-mode pen report")
        }
        XCTAssertEqual(sample.x, DecoV2.maxX)
        XCTAssertEqual(sample.y, DecoV2.maxY)
        XCTAssertEqual(sample.pressure, 0x1000)
        XCTAssertEqual(sample.tiltX, 5)
        XCTAssertEqual(sample.tiltY, -5)
        XCTAssertEqual(DecoV2.parse(bytes("07 c0 00 00 00 00 00 00 00 00")), .penLeft)
    }

    func testShortOrForeignReportsAreUnknown() {
        XCTAssertEqual(DecoV2.parse([0x02]), .unknown)
        XCTAssertEqual(DecoV2.parse(bytes("02 a0 00 00")), .unknown)
        XCTAssertEqual(DecoV2.parse(bytes("09 01 00 00 00 00 00 00")), .unknown)
    }

    /// Every vendor report from the 20-step session parses, and the measured limits hold.
    func testWholeGuidedSessionParses() throws {
        var maxX = 0, maxY = 0, maxPressure = 0, unknown = 0
        var keyMasks = Set<UInt8>()
        for line in try Fixtures.lines(Fixtures.guided) where line.tag == "VND" {
            switch DecoV2.parse(line.bytes) {
            case let .pen(s):
                maxX = max(maxX, s.x); maxY = max(maxY, s.y); maxPressure = max(maxPressure, s.pressure)
                XCTAssertTrue((-64...64).contains(s.tiltX) && (-64...64).contains(s.tiltY))
            case let .keys(mask): keyMasks.insert(mask)
            case .unknown: unknown += 1
            default: break
            }
        }
        XCTAssertEqual(unknown, 0)
        XCTAssertEqual(maxX, 50800)
        XCTAssertEqual(maxY, 31750)
        XCTAssertEqual(maxPressure, 8191)
        XCTAssertEqual(keyMasks, [0, 0x01, 0x02, 0x04, 0x08, 0x10, 0x20, 0x40, 0x80])
    }
}
