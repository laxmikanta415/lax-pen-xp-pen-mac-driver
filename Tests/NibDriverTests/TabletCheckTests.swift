import XCTest
@testable import NibDriver

final class TabletCheckTests: XCTestCase {
    /// The whole recorded capture session, fed in order, passes every hardware step.
    func testRecordedSessionPassesEveryHardwareStep() throws {
        var check = TabletCheck()
        for line in try Fixtures.lines(Fixtures.guided) where line.tag == "VND" {
            switch DecoV2.parse(line.bytes) {
            case let .pen(sample): check.feed(sample)
            case let .keys(mask): check.feed(keys: mask)
            default: break
            }
        }
        XCTAssertEqual(check.current?.kind, .drawLine, "everything up to drawing passed")
        XCTAssertEqual(check.passed.count, TabletCheck.steps.count - 1)
        XCTAssertTrue(check.skipped.isEmpty)
        let lightest = try XCTUnwrap(check.lightestTouch)
        XCTAssertLessThan(lightest, 40, "lightest recorded touch was a few units of pressure")
        check.complete(.drawLine)
        XCTAssertTrue(check.allPassed)
    }

    func testFirmTapDoesNotCountAsLight() {
        var check = TabletCheck()
        for _ in 0..<25 { check.feed(PenSample(x: 0, y: 0, pressure: 0)) }
        XCTAssertEqual(check.current?.kind, .lightTouch)
        check.feed(PenSample(x: 0, y: 0, pressure: 6000))
        check.feed(PenSample(x: 0, y: 0, pressure: 0))
        XCTAssertEqual(check.current?.kind, .lightTouch)
        XCTAssertNotNil(check.hint)
        check.feed(PenSample(x: 0, y: 0, pressure: 300))
        check.feed(PenSample(x: 0, y: 0, pressure: 0))
        XCTAssertEqual(check.current?.kind, .firmPress)
    }

    func testWrongKeyGivesAHintAndHeldKeysDoNotRepeat() {
        var check = TabletCheck()
        while check.current.map({ if case .key = $0.kind { return false } else { return true } }) == true {
            check.skip()
        }
        XCTAssertEqual(check.current?.kind, .key(0))
        check.feed(keys: 0b100)
        XCTAssertEqual(check.hint, "That was key 3. Press key 1.")
        check.feed(keys: 0b101) // key 1 added while key 3 is still held
        XCTAssertEqual(check.current?.kind, .key(1))
        check.feed(keys: 0b101) // nothing new pressed
        XCTAssertEqual(check.current?.kind, .key(1))
        check.feed(keys: 0)
        check.feed(keys: 0b10)
        XCTAssertEqual(check.current?.kind, .key(2))
    }

    func testSkippedStepsAreReported() {
        var check = TabletCheck()
        for _ in TabletCheck.steps { check.skip() }
        XCTAssertTrue(check.isFinished)
        XCTAssertFalse(check.allPassed)
        XCTAssertEqual(check.skipped.count, TabletCheck.steps.count)
    }
}
