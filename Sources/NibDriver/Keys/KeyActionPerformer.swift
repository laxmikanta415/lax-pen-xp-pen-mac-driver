import AppKit
import Carbon.HIToolbox
import CoreGraphics

/// Sends keyboard shortcuts, held keys and mouse clicks to the system. Main thread only.
final class KeyActionPerformer {
    private let source = CGEventSource(stateID: .hidSystemState)

    private static let modifierKeys: [(KeyModifiers, CGKeyCode, CGEventFlags)] = [
        (.control, CGKeyCode(kVK_Control), .maskControl),
        (.option, CGKeyCode(kVK_Option), .maskAlternate),
        (.shift, CGKeyCode(kVK_Shift), .maskShift),
        (.command, CGKeyCode(kVK_Command), .maskCommand),
    ]

    static func flags(_ modifiers: KeyModifiers) -> CGEventFlags {
        modifierKeys.reduce(into: CGEventFlags()) { flags, entry in
            if modifiers.contains(entry.0) { flags.insert(entry.2) }
        }
    }

    /// Presses and releases a shortcut. `extra` are modifiers already held by another express key.
    func tap(_ combo: KeyCombo, extra: KeyModifiers) {
        let modifiers = combo.modifiers.union(extra)
        guard let code = keyCode(for: combo) else {
            pressModifiers(combo.modifiers, down: true, alreadyHeld: extra)
            pressModifiers(combo.modifiers, down: false, alreadyHeld: extra)
            return
        }
        postKey(code, down: true, flags: Self.flags(modifiers))
        postKey(code, down: false, flags: Self.flags(modifiers))
    }

    /// Holds or releases a combo (modifiers first, then the key).
    func hold(_ combo: KeyCombo, down: Bool, extra: KeyModifiers) {
        if down {
            pressModifiers(combo.modifiers, down: true, alreadyHeld: extra)
            if let code = keyCode(for: combo) {
                postKey(code, down: true, flags: Self.flags(combo.modifiers.union(extra)))
            }
        } else {
            if let code = keyCode(for: combo) {
                postKey(code, down: false, flags: Self.flags(combo.modifiers.union(extra)))
            }
            pressModifiers(combo.modifiers, down: false, alreadyHeld: extra)
        }
    }

    /// Clicks where the pointer is.
    func click(_ button: MouseButtonChoice, flags: CGEventFlags) {
        let location = CGEvent(source: nil)?.location ?? .zero
        let (down, up, cgButton): (CGEventType, CGEventType, CGMouseButton) = {
            switch button {
            case .left: return (.leftMouseDown, .leftMouseUp, .left)
            case .right: return (.rightMouseDown, .rightMouseUp, .right)
            case .middle: return (.otherMouseDown, .otherMouseUp, .center)
            }
        }()
        for type in [down, up] {
            guard let event = CGEvent(mouseEventSource: source, mouseType: type,
                                      mouseCursorPosition: location, mouseButton: cgButton) else { continue }
            event.flags = flags
            event.setIntegerValueField(.mouseEventClickState, value: 1)
            event.post(tap: .cghidEventTap)
        }
    }

    private func keyCode(for combo: KeyCombo) -> CGKeyCode? {
        if let character = combo.character, let code = KeyboardLayout.keyCode(for: character) { return code }
        return combo.keyCode.map { CGKeyCode($0) }
    }

    private func pressModifiers(_ modifiers: KeyModifiers, down: Bool, alreadyHeld: KeyModifiers) {
        var flags = Self.flags(alreadyHeld)
        let entries = down ? Self.modifierKeys : Self.modifierKeys.reversed()
        for (modifier, code, flag) in entries where modifiers.contains(modifier) && !alreadyHeld.contains(modifier) {
            if down { flags.insert(flag) } else { flags.remove(flag) }
            postKey(code, down: down, flags: down ? flags : flags)
        }
    }

    private func postKey(_ code: CGKeyCode, down: Bool, flags: CGEventFlags) {
        guard let event = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: down) else { return }
        event.flags = flags
        event.post(tap: .cghidEventTap)
    }
}

/// Finds the key that types a character on the current keyboard layout.
public enum KeyboardLayout {
    public static func keyCode(for character: String) -> CGKeyCode? {
        let target = character.lowercased()
        for code in 0..<CGKeyCode(128) where self.character(for: code) == target {
            return code
        }
        return nil
    }

    /// The character a key types without modifiers, or nil for keys that type nothing.
    public static func character(for code: CGKeyCode) -> String? {
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let raw = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(raw).takeUnretainedValue() as Data
        return data.withUnsafeBytes { buffer -> String? in
            guard let layout = buffer.baseAddress?.assumingMemoryBound(to: UCKeyboardLayout.self) else { return nil }
            var deadKeys: UInt32 = 0
            var length = 0
            var chars = [UniChar](repeating: 0, count: 4)
            let status = UCKeyTranslate(layout, code, UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                                        OptionBits(kUCKeyTranslateNoDeadKeysBit), &deadKeys, chars.count,
                                        &length, &chars)
            guard status == noErr, length > 0 else { return nil }
            let string = String(utf16CodeUnits: chars, count: length).lowercased()
            return string.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) }) ? string : nil
        }
    }
}
