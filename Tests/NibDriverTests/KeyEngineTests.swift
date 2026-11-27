import XCTest
@testable import NibDriver

final class KeyEngineTests: XCTestCase {
    private let undo = KeyAction.shortcut(combo: .character("z", .command, name: "Undo"), repeats: true)
    private let zoom = KeyAction.shortcut(combo: .character("=", .command, name: "Zoom in"), repeats: false)
    private let pause = ExpressKeyEngine.Chord(keys: 0b11, action: .togglePause)

    private func bindings(_ first: KeyAction, _ second: KeyAction = .none, third: KeyAction = .none) -> [KeyAction] {
        [first, second, third] + Array(repeating: .none, count: 5)
    }

    func testInstantActionFiresOnPressWithoutDelay() {
        var engine = ExpressKeyEngine()
        let out = engine.update(mask: 0b100, bindings: bindings(.none, .none, third: zoom), chords: [pause], at: 1)
        XCTAssertEqual(out, [.fire(zoom)])
        XCTAssertEqual(engine.update(mask: 0, bindings: bindings(.none, .none, third: zoom), chords: [pause], at: 1.1), [])
        XCTAssertNil(engine.nextDeadline)
    }

    func testMomentaryActionLastsWhileHeld() {
        var engine = ExpressKeyEngine()
        let b = bindings(.none, .none, third: .pan)
        XCTAssertEqual(engine.update(mask: 0b100, bindings: b, chords: [], at: 0), [.begin(.pan)])
        XCTAssertEqual(engine.update(mask: 0, bindings: b, chords: [], at: 2), [.end(.pan)])
    }

    func testRepeatingShortcutRepeatsAtKeyRepeatRate() {
        var engine = ExpressKeyEngine(chordWindow: 0.08, repeatDelay: 0.4, repeatInterval: 0.1)
        let b = bindings(.none, .none, third: undo)
        XCTAssertEqual(engine.update(mask: 0b100, bindings: b, chords: [], at: 0), [.fire(undo)])
        XCTAssertEqual(engine.nextDeadline!, 0.4, accuracy: 1e-9)
        XCTAssertEqual(engine.tick(bindings: b, at: 0.3), [])
        XCTAssertEqual(engine.tick(bindings: b, at: 0.4), [.fire(undo)])
        XCTAssertEqual(engine.tick(bindings: b, at: 0.5), [.fire(undo)])
        XCTAssertEqual(engine.update(mask: 0, bindings: b, chords: [], at: 0.55), [])
        XCTAssertNil(engine.nextDeadline)
    }

    func testChordKeyWaitsBrieflyThenActsAlone() {
        var engine = ExpressKeyEngine()
        let b = bindings(undo, zoom)
        XCTAssertEqual(engine.update(mask: 0b01, bindings: b, chords: [pause], at: 0), [])
        XCTAssertEqual(engine.nextDeadline!, 0.08, accuracy: 1e-9)
        XCTAssertEqual(engine.tick(bindings: b, at: 0.08), [.fire(undo)])
    }

    func testQuickTapOnChordKeyStillActs() {
        var engine = ExpressKeyEngine()
        let b = bindings(undo, zoom)
        XCTAssertEqual(engine.update(mask: 0b01, bindings: b, chords: [pause], at: 0), [])
        XCTAssertEqual(engine.update(mask: 0, bindings: b, chords: [pause], at: 0.03), [.fire(undo)])
        XCTAssertNil(engine.nextDeadline)
    }

    func testBothKeysTogetherFireTheChordOnly() {
        var engine = ExpressKeyEngine()
        let b = bindings(undo, zoom)
        XCTAssertEqual(engine.update(mask: 0b01, bindings: b, chords: [pause], at: 0), [])
        XCTAssertEqual(engine.update(mask: 0b11, bindings: b, chords: [pause], at: 0.05), [.fire(.togglePause)])
        XCTAssertNil(engine.nextDeadline)
        // Releasing the keys does nothing more.
        XCTAssertEqual(engine.update(mask: 0b10, bindings: b, chords: [pause], at: 0.3), [])
        XCTAssertEqual(engine.update(mask: 0, bindings: b, chords: [pause], at: 0.35), [])
    }

    func testSecondKeyTooLateIsNotAChord() {
        var engine = ExpressKeyEngine()
        let b = bindings(undo, zoom)
        _ = engine.update(mask: 0b01, bindings: b, chords: [pause], at: 0)
        XCTAssertEqual(engine.tick(bindings: b, at: 0.08), [.fire(undo)])
        XCTAssertEqual(engine.update(mask: 0b11, bindings: b, chords: [pause], at: 0.2), [])
        XCTAssertEqual(engine.tick(bindings: b, at: 0.28), [.fire(zoom)])
    }

    func testChordWorksWithNoBindings() {
        // While paused the bindings are empty but the resume chord must still work.
        var engine = ExpressKeyEngine()
        _ = engine.update(mask: 0b10, bindings: [], chords: [pause], at: 0)
        XCTAssertEqual(engine.update(mask: 0b11, bindings: [], chords: [pause], at: 0.02), [.fire(.togglePause)])
    }

    func testReleaseAllEndsMomentaryActions() {
        var engine = ExpressKeyEngine()
        _ = engine.update(mask: 0b100, bindings: bindings(.none, .none, third: .precision), chords: [], at: 0)
        XCTAssertEqual(engine.releaseAll(), [.end(.precision)])
        XCTAssertNil(engine.nextDeadline)
    }

    func testRecordedKeyMasksFromTheCapture() throws {
        // Every key press in the guided session produced exactly one action with the default profile.
        var engine = ExpressKeyEngine()
        let profile = KeyProfile.standard
        var fired: [KeyAction] = []
        for line in try Fixtures.lines(Fixtures.guided) where line.tag == "VND" {
            guard case let .keys(mask) = DecoV2.parse(line.bytes) else { continue }
            for output in engine.update(mask: mask, bindings: profile.keys, chords: [pause], at: line.time)
                + engine.tick(bindings: profile.keys, at: line.time + 1) {
                if case let .fire(action) = output { fired.append(action) }
                if case let .begin(action) = output { fired.append(action) }
            }
        }
        // 8 keys x 3 presses.
        XCTAssertEqual(fired.count, 24)
        XCTAssertEqual(Set(fired.map(\.title)), Set(profile.keys.map(\.title)))
    }
}

final class KeySettingsTests: XCTestCase {
    func testDefaultLayout() {
        let keys = KeyProfile.standard.keys
        XCTAssertEqual(keys.map(\.title), ["Undo", "Redo", "Pan", "Draw Anywhere", "Scroll up", "Scroll down",
                                           "Switch screen", "Notebook"])
        XCTAssertEqual(KeyProfile.drawAnywhere.keys.map(\.title),
                       ["Undo ink", "Redo ink", "Next tool", "Draw Anywhere", "Next color", "Eraser (hold)",
                        "Clear ink", "Board"])
    }

    func testComboDisplay() {
        XCTAssertEqual(KeyCombo.character("z", [.shift, .command]).display, "⇧⌘Z")
        XCTAssertEqual(KeyCombo.key(SpecialKeys.space).display, "Space")
        XCTAssertEqual(KeyCombo(modifiers: [.option, .command]).display, "⌥⌘")
        XCTAssertEqual(KeyCombo().display, "None")
    }

    func testProfilesSurviveSaving() throws {
        var s = DriverSettings()
        s.keyProfiles[0].keys[6] = .click(button: .right)
        s.keyProfiles.append(KeyProfile(name: "Notes", appBundleIDs: ["com.apple.Notes"],
                                        keys: [.hold(combo: KeyCombo(modifiers: [.option]))]))
        let restored = try DriverSettings.decode(s.encoded())
        XCTAssertEqual(restored, s)
        XCTAssertEqual(restored.keyProfiles[3].keys.count, 8, "short key lists are padded to 8")
    }

    func testProfileForApp() {
        let s = DriverSettings()
        XCTAssertEqual(s.keyProfile(forApp: "org.krita").id, "drawing-apps")
        XCTAssertEqual(s.keyProfile(forApp: "com.apple.Notes").id, KeyProfile.defaultID)
        XCTAssertEqual(s.keyProfile(forApp: nil).id, KeyProfile.defaultID)
        // Older settings files without the Draw Anywhere profile still get it.
        var old = DriverSettings()
        old.keyProfiles = [KeyProfile.standard]
        XCTAssertEqual(old.keyProfile(id: KeyProfile.drawAnywhereID)?.keys, KeyProfile.drawAnywhere.keys)
    }

    func testPrecisionSlowsThePointer() {
        var settings = DriverSettings()
        settings.smoothing = 0
        var p = PenPipeline(settings: settings, mapper: AreaMapper(screen: CGRect(x: 0, y: 0, width: 1600, height: 1000),
                                                                    keepAspectRatio: false))
        let start = p.process(PenSample(x: 25400, y: 15875, pressure: 0), at: 0).location
        p.setPrecision(true)
        let moved = p.process(PenSample(x: 25400 + 5080, y: 15875, pressure: 0), at: 0.004).location
        // One inch of pen travel is 160 points normally, 40 points at quarter speed.
        XCTAssertEqual(moved.x - start.x, 40, accuracy: 0.01)
        p.setPrecision(false)
        let normal = p.process(PenSample(x: 25400 + 5080, y: 15875, pressure: 0), at: 0.008).location
        XCTAssertEqual(normal.x - start.x, 160, accuracy: 0.2)
    }
}
