import XCTest
@testable import NibDriver

final class SettingsTests: XCTestCase {
    func testRoundTrip() throws {
        var s = DriverSettings()
        s.tipThreshold = 77
        s.leftHanded = true
        s.smoothing = 0.2
        XCTAssertEqual(try DriverSettings.decode(s.encoded()), s)
    }

    func testMissingFieldsGetDefaultsAndUnknownFieldsAreIgnored() throws {
        // A file from an older or newer Nib: one known field, one field this version does not have.
        let json = #"{"tipThreshold": 120, "someFutureSetting": true}"#
        let s = try DriverSettings.decode(Data(json.utf8))
        var expected = DriverSettings()
        expected.tipThreshold = 120
        XCTAssertEqual(s, expected)
    }

    func testCorruptFileThrows() {
        XCTAssertThrowsError(try DriverSettings.decode(Data("not json".utf8)))
        XCTAssertThrowsError(try DriverSettings.decode(Data("[1, 2]".utf8)))
        XCTAssertThrowsError(try DriverSettings.decode(Data(#"{"tipThreshold": "high"}"#.utf8)))
    }
}
