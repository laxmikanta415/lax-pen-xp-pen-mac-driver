import XCTest
@testable import NibDriver

final class SettingsUpgradeTests: XCTestCase {
    /// A settings file saved by version 1.0, with the old key layout.
    private func oldFile(keys: [KeyAction]) throws -> Data {
        var old = DriverSettings()
        old.keyProfiles[0].keys = keys
        var dict = try JSONSerialization.jsonObject(with: old.encoded()) as! [String: Any]
        dict.removeValue(forKey: "settingsVersion")
        return try JSONSerialization.data(withJSONObject: dict)
    }

    private let zoomIn = KeyAction.shortcut(combo: .character("=", .command, name: "Zoom in"), repeats: false)
    private let zoomOut = KeyAction.shortcut(combo: .character("-", .command, name: "Zoom out"), repeats: false)

    func testOldDefaultsMoveToScrollAndNotebook() throws {
        let keys = KeyProfile.standard.keys.enumerated().map { i, k in i == 4 ? zoomIn : i == 5 ? zoomOut : i == 7 ? .showKeyMap : k }
        let upgraded = try DriverSettings.decode(oldFile(keys: keys))
        XCTAssertEqual(upgraded.keyProfiles[0].keys, KeyProfile.standard.keys)
        XCTAssertEqual(upgraded.settingsVersion, DriverSettings.currentVersion)
    }

    func testKeysTheUserChangedAreKept() throws {
        var keys = KeyProfile.standard.keys
        keys[4] = .click(button: .right)
        keys[5] = zoomOut
        let upgraded = try DriverSettings.decode(oldFile(keys: keys))
        XCTAssertEqual(upgraded.keyProfiles[0].keys[4], .click(button: .right), "a custom key stays")
        XCTAssertEqual(upgraded.keyProfiles[0].keys[5], .scroll(up: false), "an untouched old default moves")
    }

    func testCurrentFilesAreNotChanged() throws {
        var current = DriverSettings()
        current.keyProfiles[0].keys[4] = zoomIn
        let decoded = try DriverSettings.decode(current.encoded())
        XCTAssertEqual(decoded.keyProfiles[0].keys[4], zoomIn, "the upgrade runs only once")
    }

    func testScrollSpeedRamps() {
        XCTAssertEqual(KeyScroller.speed(after: 0), KeyScroller.slowSpeed)
        XCTAssertEqual(KeyScroller.speed(after: 5), KeyScroller.fastSpeed)
        XCTAssertGreaterThan(KeyScroller.speed(after: 0.5), KeyScroller.slowSpeed)
    }

    func testScrollKeysAreHoldActions() {
        XCTAssertEqual(KeyAction.scroll(up: true).kind, .momentary)
        XCTAssertEqual(KeyAction.scroll(up: false).title, "Scroll down")
    }
}
