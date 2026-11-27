import Foundation

/// One step of the Tablet Check.
public struct CheckStep: Equatable, Identifiable, Sendable {
    public enum Kind: Equatable, Hashable, Sendable {
        case hover
        case lightTouch
        case firmPress
        case lowerButton
        case upperButton
        case key(Int)
        /// Confirmed by the app: a line drawn in its test area arrived with pen pressure.
        case drawLine
    }

    public let kind: Kind
    public var id: Kind { kind }

    public var title: String {
        switch kind {
        case .hover: return "Hover"
        case .lightTouch: return "Light touch"
        case .firmPress: return "Firm press"
        case .lowerButton: return "Lower side button"
        case .upperButton: return "Upper side button"
        case let .key(i): return "Express key \(i + 1)"
        case .drawLine: return "Draw a line"
        }
    }

    public var instruction: String {
        switch kind {
        case .hover: return "Hold the pen just above the tablet without touching it."
        case .lightTouch: return "Tap the tablet as lightly as you can."
        case .firmPress: return "Press the tip down firmly."
        case .lowerButton: return "Hover the pen and press the side button nearer the tip."
        case .upperButton: return "Hover the pen and press the side button farther from the tip."
        case let .key(i): return "Press round key \(i + 1), counting from the top."
        case .drawLine: return "Draw a line in the box below, starting light and pressing harder."
        }
    }
}

/// Step-by-step check that every part of the tablet works. Pure logic: feed it raw samples and
/// key masks, it moves through the steps in order. Only the current step reacts.
public struct TabletCheck: Sendable {
    public static let steps: [CheckStep] = [.hover, .lightTouch, .firmPress, .lowerButton, .upperButton]
        .map { CheckStep(kind: $0) }
        + (0..<DecoV2.expressKeyCount).map { CheckStep(kind: .key($0)) }
        + [CheckStep(kind: .drawLine)]

    /// A light touch must peak below this (30% of full pressure).
    public static let lightLimit = Int(0.3 * Double(DecoV2.maxPressure))
    /// A firm press must reach this (70% of full pressure).
    public static let firmLevel = Int(0.7 * Double(DecoV2.maxPressure))
    /// Reports in a row without touching that count as hovering (about 80 ms).
    static let hoverReports = 20

    public private(set) var index = 0
    public private(set) var passed: Set<CheckStep.Kind> = []
    public private(set) var skipped: Set<CheckStep.Kind> = []
    /// Lightest pressure (raw) at which the tablet registered a touch during the check.
    public private(set) var lightestTouch: Int?
    /// A hint for the current step, for example after the wrong key was pressed.
    public private(set) var hint: String?

    private var hoverRun = 0
    private var touchPeak = 0
    private var lastMask: UInt8 = 0

    public init() {}

    public var current: CheckStep? { index < Self.steps.count ? Self.steps[index] : nil }
    public var isFinished: Bool { current == nil }
    public var allPassed: Bool { isFinished && skipped.isEmpty }

    public mutating func feed(_ sample: PenSample) {
        if sample.pressure > 0, lightestTouch.map({ sample.pressure < $0 }) ?? true, touchPeak == 0 {
            lightestTouch = sample.pressure
        }
        guard let step = current else { return }
        switch step.kind {
        case .hover:
            hoverRun = sample.pressure == 0 ? hoverRun + 1 : 0
            if hoverRun >= Self.hoverReports { pass() }
        case .lightTouch:
            if sample.pressure > 0 {
                touchPeak = max(touchPeak, sample.pressure)
            } else if touchPeak > 0 {
                if touchPeak < Self.lightLimit {
                    pass()
                } else {
                    hint = "That was a firm touch. Try a lighter tap."
                }
                touchPeak = 0
                return
            }
        case .firmPress:
            if sample.pressure >= Self.firmLevel { pass() }
        case .lowerButton:
            if sample.lowerButton && sample.pressure == 0 { pass() }
            else if sample.upperButton && sample.pressure == 0 { hint = "That was the upper button. Press the one nearer the tip." }
        case .upperButton:
            if sample.upperButton && sample.pressure == 0 { pass() }
        case .key, .drawLine:
            break
        }
        if sample.pressure == 0 { touchPeak = 0 }
    }

    public mutating func feed(keys mask: UInt8) {
        defer { lastMask = mask }
        guard let step = current, case let .key(wanted) = step.kind else { return }
        let pressed = mask & ~lastMask
        guard pressed != 0 else { return }
        if pressed & (1 << wanted) != 0 {
            pass()
        } else if let other = (0..<8).first(where: { pressed & (1 << $0) != 0 }) {
            hint = "That was key \(other + 1). Press key \(wanted + 1)."
        }
    }

    /// Marks a step the app verified itself (the drawn line).
    public mutating func complete(_ kind: CheckStep.Kind) {
        guard current?.kind == kind else { return }
        pass()
    }

    public mutating func skip() {
        guard let step = current else { return }
        skipped.insert(step.kind)
        advance()
    }

    private mutating func pass() {
        guard let step = current else { return }
        passed.insert(step.kind)
        advance()
    }

    private mutating func advance() {
        index += 1
        hint = nil
        hoverRun = 0
        touchPeak = 0
    }
}
