import CoreGraphics
import Foundation

/// Scrolls the window under the pointer while a Scroll key is held. Main thread only.
final class KeyScroller {
    private let source = CGEventSource(stateID: .hidSystemState)
    private var timer: Timer?
    private var direction = 0.0
    private var started = Date()

    /// A tap moves about one mouse-wheel notch.
    static let firstStep = 40.0
    /// Hold speed in points per second, rising from `slowSpeed` to `fastSpeed` over `rampTime`.
    static let slowSpeed = 400.0
    static let fastSpeed = 1400.0
    static let rampTime = 1.0
    static let tick = 1.0 / 60

    func start(up: Bool) {
        stop()
        direction = up ? 1 : -1
        started = Date()
        post(Self.firstStep)
        timer = Timer.scheduledTimer(withTimeInterval: Self.tick, repeats: true) { [weak self] _ in
            guard let self else { return }
            let held = Date().timeIntervalSince(self.started)
            // Short delay before continuous scrolling, so a tap stays a single step.
            guard held > 0.25 else { return }
            self.post(Self.speed(after: held - 0.25) * Self.tick)
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    static func speed(after seconds: Double) -> Double {
        let t = min(max(seconds / rampTime, 0), 1)
        return slowSpeed + (fastSpeed - slowSpeed) * t
    }

    private func post(_ points: Double) {
        // Positive scrolls toward the top of a document.
        let amount = Int32((points * direction).rounded())
        guard amount != 0, let event = CGEvent(scrollWheelEvent2Source: source, units: .pixel, wheelCount: 1,
                                               wheel1: amount, wheel2: 0, wheel3: 0) else { return }
        event.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        event.post(tap: .cghidEventTap)
    }
}
