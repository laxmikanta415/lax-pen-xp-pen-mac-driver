import AppKit

/// Runs the express-key engine against the real clock and performs the system-level actions.
/// Nib-level actions (pan, precision, pause, screens, key map) are handed to `onAction`.
/// Main thread only.
final class KeyController {
    /// Bindings for the app in front right now.
    var bindings: () -> [KeyAction] = { [] }
    var chords: () -> [ExpressKeyEngine.Chord] = { [] }
    /// Every action that fires, begins or ends, including system ones (for on-screen hints).
    var onAction: (ExpressKeyEngine.Output) -> Void = { _ in }

    private var engine: ExpressKeyEngine
    private let performer = KeyActionPerformer()
    private var timer: Timer?
    private var heldModifierCombos: [KeyCombo] = []

    init() {
        engine = ExpressKeyEngine(repeatDelay: NSEvent.keyRepeatDelay, repeatInterval: NSEvent.keyRepeatInterval)
    }

    /// Modifiers currently held by express keys, to add to pen clicks.
    var heldModifiers: KeyModifiers {
        heldModifierCombos.reduce(into: KeyModifiers()) { $0.formUnion($1.modifiers) }
    }

    func handle(mask: UInt8, at time: Double) {
        perform(engine.update(mask: mask, bindings: bindings(), chords: chords(), at: time))
    }

    func releaseAll() {
        perform(engine.releaseAll())
        timer?.invalidate()
        timer = nil
    }

    private func tick() {
        perform(engine.tick(bindings: bindings(), at: Clock.now()))
    }

    private func perform(_ outputs: [ExpressKeyEngine.Output]) {
        for output in outputs {
            switch output {
            case let .fire(.shortcut(combo, _)):
                performer.tap(combo, extra: heldModifiers)
            case let .fire(.click(button)):
                performer.click(button, flags: KeyActionPerformer.flags(heldModifiers))
            case let .begin(.hold(combo)):
                performer.hold(combo, down: true, extra: heldModifiers)
                heldModifierCombos.append(combo)
            case let .end(.hold(combo)):
                if let index = heldModifierCombos.firstIndex(of: combo) { heldModifierCombos.remove(at: index) }
                performer.hold(combo, down: false, extra: heldModifiers)
            default:
                break
            }
            onAction(output)
        }
        schedule()
    }

    private func schedule() {
        timer?.invalidate()
        timer = nil
        guard let deadline = engine.nextDeadline else { return }
        let delay = max(0.001, deadline - Clock.now())
        timer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in self?.tick() }
    }
}
