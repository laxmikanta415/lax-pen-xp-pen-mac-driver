import Foundation

/// Everything the user can tune. Defaults come from the measurements in docs/PROTOCOL.md.
public struct DriverSettings: Codable, Equatable, Sendable {
    /// Raw pressure at which a stroke starts (0...8191). The stroke ends at half this value, so it
    /// never flickers. Lightest measured first contact: 4 to 31.
    public var tipThreshold: Int = 40
    /// Fraction of the pen's range (0...1) that already counts as full pressure.
    public var fullPressureAt: Double = 0.8
    /// Pressure curve exponent. Below 1 = soft (light touch gives a fuller line), 1 = linear, above 1 = firm.
    public var pressureCurve: Double = 0.6
    /// Smallest pressure sent while the tip is down, so a feather-light touch still leaves visible ink.
    public var minimumPressureWhileDown: Double = 0.02

    /// Position smoothing strength, 0 (off) ... 1 (strongest). Measured jitter at rest is under 12 tablet units.
    public var smoothing: Double = 0.5
    /// How fast smoothing steps aside when the pen moves (1-Euro beta, per tablet unit/second).
    public var smoothingSpeedResponse: Double = 0.005
    /// Light smoothing of pressure. Measured wobble while holding steady is about +-7%.
    public var pressureSmoothing: Bool = true

    /// Side buttons pressed while the tip is already down are ignored. The grip presses them by
    /// accident during hard strokes (measured in step 5).
    public var ignoreSideButtonsWhileDrawing: Bool = true
    /// Side buttons send a complete click the moment they are pressed. macOS closes a context menu
    /// when a button is held and then released, and people hold pen buttons 0.2 to 2.4 s
    /// (measured), so press-and-hold would make menus vanish. Off = hold behaviour (allows right-drag).
    public var sideButtonsClickOnPress: Bool = true

    /// Keep the tablet's area proportional to the display so circles stay round.
    public var keepAspectRatio: Bool = true
    /// Index into `Displays.all()`. 0 = main display.
    public var displayIndex: Int = 0
    /// Tablet turned 180 degrees, keys on the right.
    public var leftHanded: Bool = false
    /// Distance in screen points within which two taps count as a double-click.
    public var doubleClickDistance: Double = 8

    /// Express-key profiles. The first one (id "default") applies to every app without its own profile.
    public var keyProfiles: [KeyProfile] = KeyProfile.defaults
    /// Pressing keys 1 and 2 together pauses or resumes the pen.
    public var pauseChord: Bool = true
    /// Show the action's name on screen when an express key is pressed.
    public var showKeyHints: Bool = true
    /// Show the floating pen button that starts and stops Draw Anywhere.
    public var showPenButton: Bool = true
    /// Pointer speed while Precision is held, as a fraction of normal.
    public var precisionScale: Double = 0.25

    /// Bumped when defaults change in a way saved settings should pick up. See `upgrade`.
    public var settingsVersion: Int = DriverSettings.currentVersion
    public static let currentVersion = 2

    public init() {}

    /// Raw pressure at or below which a stroke ends.
    public var tipReleaseThreshold: Int { max(1, tipThreshold / 2) }

    /// 1-Euro cutoff at rest for the chosen strength: 30 Hz (barely any) to 2 Hz (strong).
    /// Strength 0 switches smoothing off.
    public var positionMinCutoff: Double {
        guard smoothing > 0 else { return 1000 }
        let s = min(max(smoothing, 0), 1)
        return exp(log(30.0) + s * (log(2.0) - log(30.0)))
    }

    static let pressureSmoothingCutoff = 12.0
    static let pressureSmoothingBeta = 0.0005
    var pressureMinCutoff: Double { pressureSmoothing ? Self.pressureSmoothingCutoff : 1000 }

    /// A profile by id. Built-in profiles missing from older settings files fall back to their defaults.
    public func keyProfile(id: String) -> KeyProfile? {
        keyProfiles.first(where: { $0.id == id }) ?? KeyProfile.defaults.first(where: { $0.id == id })
    }

    /// The profile for an app, or the default profile.
    public func keyProfile(forApp bundleID: String?) -> KeyProfile {
        if let bundleID, let match = keyProfiles.first(where: { $0.appBundleIDs.contains(bundleID) }) {
            return match
        }
        return keyProfiles.first(where: \.isDefault) ?? keyProfiles.first ?? KeyProfile.standard
    }

    // MARK: Persistence

    /// Decodes settings saved by any version of Nib: missing fields get today's defaults and
    /// unknown fields are ignored, so adding a setting never resets the user's other choices.
    public static func decode(_ data: Data) throws -> DriverSettings {
        guard let stored = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw CocoaError(.coderReadCorrupt)
        }
        let defaultsData = try JSONEncoder().encode(DriverSettings())
        var merged = try JSONSerialization.jsonObject(with: defaultsData) as! [String: Any]
        for (key, value) in stored where merged[key] != nil { merged[key] = value }
        if stored["settingsVersion"] == nil { merged["settingsVersion"] = 1 }
        var settings = try JSONDecoder().decode(DriverSettings.self, from: JSONSerialization.data(withJSONObject: merged))
        settings.upgrade()
        return settings
    }

    /// Moves settings saved by older versions to new defaults, but only for keys the user never changed.
    mutating func upgrade() {
        if settingsVersion < 2, let index = keyProfiles.firstIndex(where: \.isDefault) {
            var keys = keyProfiles[index].keys
            let oldZoomIn = KeyAction.shortcut(combo: .character("=", .command, name: "Zoom in"), repeats: false)
            let oldZoomOut = KeyAction.shortcut(combo: .character("-", .command, name: "Zoom out"), repeats: false)
            if keys[4] == oldZoomIn { keys[4] = .scroll(up: true) }
            if keys[5] == oldZoomOut { keys[5] = .scroll(up: false) }
            if keys[7] == .showKeyMap { keys[7] = .openNotebook }
            keyProfiles[index].keys = keys
        }
        settingsVersion = Self.currentVersion
    }

    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self)
    }
}
