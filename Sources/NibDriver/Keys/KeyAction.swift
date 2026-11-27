import Foundation

public struct KeyModifiers: OptionSet, Codable, Hashable, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }

    public static let control = KeyModifiers(rawValue: 1 << 0)
    public static let option = KeyModifiers(rawValue: 1 << 1)
    public static let shift = KeyModifiers(rawValue: 1 << 2)
    public static let command = KeyModifiers(rawValue: 1 << 3)

    /// In the order macOS menus show them.
    public var symbols: String {
        (contains(.control) ? "⌃" : "") + (contains(.option) ? "⌥" : "")
            + (contains(.shift) ? "⇧" : "") + (contains(.command) ? "⌘" : "")
    }
}

/// A key plus modifiers. Printable keys are stored by character so they follow the keyboard
/// layout; `keyCode` is the fallback and the only identity for special keys like Space or arrows.
public struct KeyCombo: Codable, Hashable, Sendable {
    public var keyCode: UInt16?
    public var character: String?
    public var modifiers: KeyModifiers
    /// Friendly name shown on screen, for example "Undo". Nil shows the keys instead.
    public var name: String?

    public init(keyCode: UInt16? = nil, character: String? = nil, modifiers: KeyModifiers = [], name: String? = nil) {
        self.keyCode = keyCode
        self.character = character
        self.modifiers = modifiers
        self.name = name
    }

    public static func character(_ c: String, _ modifiers: KeyModifiers = [], name: String? = nil) -> KeyCombo {
        KeyCombo(character: c, modifiers: modifiers, name: name)
    }

    public static func key(_ code: UInt16, _ modifiers: KeyModifiers = [], name: String? = nil) -> KeyCombo {
        KeyCombo(keyCode: code, modifiers: modifiers, name: name)
    }

    public var hasKey: Bool { keyCode != nil || character != nil }
    public var isEmpty: Bool { !hasKey && modifiers.isEmpty }

    public var keyDisplay: String {
        if let character, !character.isEmpty { return character.uppercased() }
        if let keyCode { return SpecialKeys.name(keyCode) ?? "Key \(keyCode)" }
        return ""
    }

    /// "⇧⌘Z", "⌘+", "Space".
    public var display: String {
        isEmpty ? "None" : modifiers.symbols + keyDisplay
    }
}

public enum SpecialKeys {
    public static let space: UInt16 = 49
    public static let escape: UInt16 = 53

    private static let names: [UInt16: String] = [
        49: "Space", 36: "↩", 76: "⌤", 48: "⇥", 51: "⌫", 117: "⌦", 53: "⎋",
        123: "←", 124: "→", 125: "↓", 126: "↑", 115: "↖", 119: "↘", 116: "⇞", 121: "⇟",
        122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8",
        101: "F9", 109: "F10", 103: "F11", 111: "F12",
    ]

    /// Names for keys that do not type a character. Nil for ordinary keys.
    public static func name(_ code: UInt16) -> String? { names[code] }
}

public enum MouseButtonChoice: String, Codable, CaseIterable, Sendable {
    case left, right, middle
}

public enum KeyAction: Codable, Hashable, Sendable {
    case none
    /// Sent once on press. With `repeats`, it repeats while held at the system key-repeat rate.
    case shortcut(combo: KeyCombo, repeats: Bool)
    /// Keys held down for as long as the express key is held, for example Space to pan in drawing apps.
    case hold(combo: KeyCombo)
    case click(button: MouseButtonChoice)
    /// While held, dragging with the pen scrolls instead of drawing.
    case pan
    /// Scrolls the window under the pointer while held: a quick step on a tap, smooth scrolling on a hold.
    case scroll(up: Bool)
    /// While held, the pointer moves slower for fine detail.
    case precision
    case nextDisplay
    case togglePause
    case showKeyMap
    case openSettings
    /// Opens the notebook window.
    case openNotebook
    /// Draw Anywhere: show or hide the ink layer.
    case toggleInk
    case inkUndo
    case inkRedo
    case inkNextTool
    case inkNextColor
    /// Erase while held, then return to the previous tool.
    case inkEraser
    case inkClear
    /// Cycle the background: none, white board, dark board, grid.
    case inkBoard

    public enum Kind { case instant, momentary, nothing }

    public var kind: Kind {
        switch self {
        case .none: return .nothing
        case let .shortcut(combo, _): return combo.isEmpty ? .nothing : .instant
        case let .hold(combo): return combo.isEmpty ? .nothing : .momentary
        case .pan, .precision, .inkEraser, .scroll: return .momentary
        case .click, .nextDisplay, .togglePause, .showKeyMap, .openSettings, .openNotebook, .toggleInk, .inkUndo, .inkRedo,
             .inkNextTool, .inkNextColor, .inkClear, .inkBoard:
            return .instant
        }
    }

    public var title: String {
        switch self {
        case .none: return "Nothing"
        case let .shortcut(combo, _): return combo.name ?? combo.display
        case let .hold(combo): return combo.name ?? "Hold \(combo.display)"
        case let .click(button):
            switch button {
            case .left: return "Click"
            case .right: return "Right click"
            case .middle: return "Middle click"
            }
        case .pan: return "Pan"
        case let .scroll(up): return up ? "Scroll up" : "Scroll down"
        case .precision: return "Precision"
        case .nextDisplay: return "Switch screen"
        case .togglePause: return "Pause pen"
        case .showKeyMap: return "Show key map"
        case .openSettings: return "Lax Pen Settings"
        case .openNotebook: return "Notebook"
        case .toggleInk: return "Draw Anywhere"
        case .inkUndo: return "Undo ink"
        case .inkRedo: return "Redo ink"
        case .inkNextTool: return "Next tool"
        case .inkNextColor: return "Next color"
        case .inkEraser: return "Eraser (hold)"
        case .inkClear: return "Clear ink"
        case .inkBoard: return "Board"
        }
    }
}

/// What the 8 express keys do, for all apps (the default profile) or for chosen apps.
public struct KeyProfile: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var name: String
    /// Apps this profile applies to. Empty for the default profile.
    public var appBundleIDs: [String]
    /// Always exactly `DecoV2.expressKeyCount` entries, top key first.
    public var keys: [KeyAction]

    public init(id: String = UUID().uuidString, name: String, appBundleIDs: [String] = [], keys: [KeyAction]) {
        self.id = id
        self.name = name
        self.appBundleIDs = appBundleIDs
        self.keys = Self.normalised(keys)
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        appBundleIDs = try c.decodeIfPresent([String].self, forKey: .appBundleIDs) ?? []
        keys = Self.normalised(try c.decode([KeyAction].self, forKey: .keys))
    }

    private static func normalised(_ keys: [KeyAction]) -> [KeyAction] {
        let n = DecoV2.expressKeyCount
        return Array(keys.prefix(n)) + Array(repeating: .none, count: max(0, n - keys.count))
    }

    public var isDefault: Bool { id == Self.defaultID }

    public static let defaultID = "default"

    static let undo = KeyAction.shortcut(combo: .character("z", .command, name: "Undo"), repeats: true)
    static let redo = KeyAction.shortcut(combo: .character("z", [.shift, .command], name: "Redo"), repeats: true)

    /// Notes and writing in any app.
    public static let standard = KeyProfile(id: defaultID, name: "All apps", keys: [
        undo,
        redo,
        .pan,
        .toggleInk,
        .scroll(up: true),
        .scroll(up: false),
        .nextDisplay,
        .openNotebook,
    ])

    /// Apps with their own brush tools, where Space-drag pans and [ ] change brush size.
    public static let drawingApps = KeyProfile(id: "drawing-apps", name: "Drawing apps",
                                               appBundleIDs: ["org.krita", "com.adobe.Photoshop"], keys: [
        undo,
        redo,
        .hold(combo: .key(SpecialKeys.space, name: "Pan")),
        .shortcut(combo: .character("e", name: "Eraser"), repeats: false),
        .shortcut(combo: .character("b", name: "Brush"), repeats: false),
        .shortcut(combo: .character("[", name: "Smaller brush"), repeats: true),
        .shortcut(combo: .character("]", name: "Bigger brush"), repeats: true),
        .showKeyMap,
    ])

    public static let drawAnywhereID = "draw-anywhere"

    /// Used instead of the app's profile while Draw Anywhere is on.
    public static let drawAnywhere = KeyProfile(id: drawAnywhereID, name: "While Draw Anywhere is on", keys: [
        .inkUndo,
        .inkRedo,
        .inkNextTool,
        .toggleInk,
        .inkNextColor,
        .inkEraser,
        .inkClear,
        .inkBoard,
    ])

    public var isDrawAnywhere: Bool { id == Self.drawAnywhereID }

    public static let defaults = [standard, drawAnywhere, drawingApps]
}
