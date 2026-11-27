import Foundation

/// Turns express-key bitmasks into actions. Pure logic with explicit time, so it is testable.
///
/// - Instant actions fire on press, with no delay. Repeating shortcuts repeat while held.
/// - Momentary actions begin on press and end on release.
/// - Keys that belong to a chord wait `chordWindow` for their partner before acting.
public struct ExpressKeyEngine: Sendable {
    public enum Output: Equatable, Sendable {
        case fire(KeyAction)
        case begin(KeyAction)
        case end(KeyAction)
    }

    public struct Chord: Equatable, Sendable {
        public var keys: UInt8
        public var action: KeyAction
        public init(keys: UInt8, action: KeyAction) {
            self.keys = keys
            self.action = action
        }
    }

    public var chordWindow: Double
    public var repeatDelay: Double
    public var repeatInterval: Double

    private var down: UInt8 = 0
    private var pending: [Int: Double] = [:]
    private var held: [Int: KeyAction] = [:]
    private var nextRepeat: [Int: Double] = [:]
    private var latched: UInt8 = 0

    public init(chordWindow: Double = 0.08, repeatDelay: Double = 0.4, repeatInterval: Double = 0.08) {
        self.chordWindow = chordWindow
        self.repeatDelay = repeatDelay
        self.repeatInterval = repeatInterval
    }

    /// When `tick` next has something to do.
    public var nextDeadline: Double? {
        (pending.values.map { $0 + chordWindow } + nextRepeat.values).min()
    }

    public mutating func update(mask: UInt8, bindings: [KeyAction], chords: [Chord], at time: Double) -> [Output] {
        var out: [Output] = []
        let pressed = mask & ~down
        let released = down & ~mask
        down = mask

        for key in Self.bits(released) {
            let bit = UInt8(1) << key
            if latched & bit != 0 {
                latched &= ~bit
                continue
            }
            if pending.removeValue(forKey: key) != nil {
                // Released before the chord window ran out: it was a quick tap.
                out += press(key, bindings: bindings, at: time)
            }
            out += release(key)
        }

        for key in Self.bits(pressed) {
            let bit = UInt8(1) << key
            let pendingMask = pending.keys.reduce(UInt8(0)) { $0 | (1 << $1) }
            if let chord = chords.first(where: { chord in
                chord.keys & bit != 0 && chord.keys & mask == chord.keys
                    && (chord.keys & ~bit) & ~pendingMask == 0
            }) {
                for member in Self.bits(chord.keys) { pending.removeValue(forKey: member) }
                latched |= chord.keys
                out.append(.fire(chord.action))
            } else if chords.contains(where: { $0.keys & bit != 0 && $0.keys.nonzeroBitCount > 1 }) {
                pending[key] = time
            } else {
                out += press(key, bindings: bindings, at: time)
            }
        }
        return out
    }

    public mutating func tick(bindings: [KeyAction], at time: Double) -> [Output] {
        var out: [Output] = []
        for (key, start) in pending.sorted(by: { $0.key < $1.key }) where time - start >= chordWindow - 0.0001 {
            pending.removeValue(forKey: key)
            out += press(key, bindings: bindings, at: time)
        }
        for (key, due) in nextRepeat.sorted(by: { $0.key < $1.key }) where due <= time + 0.0001 {
            guard let action = held[key] else { continue }
            out.append(.fire(action))
            nextRepeat[key] = time + repeatInterval
        }
        return out
    }

    /// Ends everything in progress, for example when the tablet is unplugged.
    public mutating func releaseAll() -> [Output] {
        let out = held.sorted(by: { $0.key < $1.key }).compactMap { _, action in
            action.kind == .momentary ? Output.end(action) : nil
        }
        held.removeAll()
        pending.removeAll()
        nextRepeat.removeAll()
        latched = 0
        down = 0
        return out
    }

    private mutating func press(_ key: Int, bindings: [KeyAction], at time: Double) -> [Output] {
        let action = bindings.indices.contains(key) ? bindings[key] : .none
        switch action.kind {
        case .nothing:
            return []
        case .instant:
            if case .shortcut(_, true) = action {
                held[key] = action
                nextRepeat[key] = time + repeatDelay
            }
            return [.fire(action)]
        case .momentary:
            held[key] = action
            return [.begin(action)]
        }
    }

    private mutating func release(_ key: Int) -> [Output] {
        nextRepeat.removeValue(forKey: key)
        guard let action = held.removeValue(forKey: key) else { return [] }
        return action.kind == .momentary ? [.end(action)] : []
    }

    static func bits(_ mask: UInt8) -> [Int] {
        (0..<8).filter { mask & (1 << $0) != 0 }
    }
}
