import Foundation

/// 1-Euro filter (Casiez, Roussel, Vogel 2012): strong smoothing when the input moves slowly,
/// little lag when it moves fast. Works on 2D values. The cutoff adapts to the 2D speed.
public struct OneEuroFilter: Sendable {
    /// Cutoff frequency in Hz when the input is still. Lower = smoother, more lag at rest.
    public var minCutoff: Double
    /// How fast the cutoff rises with speed (Hz per unit/second). Higher = less lag when moving.
    public var beta: Double
    /// Cutoff for the speed estimate itself, in Hz.
    public var derivativeCutoff: Double

    private var value: SIMD2<Double>?
    private var derivative = SIMD2<Double>(0, 0)
    private var lastTime: Double = 0

    public init(minCutoff: Double, beta: Double, derivativeCutoff: Double = 1) {
        self.minCutoff = minCutoff
        self.beta = beta
        self.derivativeCutoff = derivativeCutoff
    }

    public mutating func reset() {
        value = nil
        derivative = .zero
    }

    /// - Parameter time: seconds, monotonic.
    public mutating func filter(_ input: SIMD2<Double>, at time: Double) -> SIMD2<Double> {
        guard let previous = value else {
            value = input
            lastTime = time
            return input
        }
        // Reports can share a timestamp when the USB stack batches them. Treat that as 1 ms.
        let dt = max(time - lastTime, 0.001)
        lastTime = time
        let rawDerivative = (input - previous) / dt
        derivative = Self.lowPass(derivative, rawDerivative, alpha: Self.alpha(cutoff: derivativeCutoff, dt: dt))
        let speed = (derivative * derivative).sum().squareRoot()
        let cutoff = minCutoff + beta * speed
        let output = Self.lowPass(previous, input, alpha: Self.alpha(cutoff: cutoff, dt: dt))
        value = output
        return output
    }

    public mutating func filter(_ input: Double, at time: Double) -> Double {
        filter(SIMD2(input, 0), at: time).x
    }

    private static func alpha(cutoff: Double, dt: Double) -> Double {
        let tau = 1 / (2 * Double.pi * cutoff)
        return 1 / (1 + tau / dt)
    }

    private static func lowPass(_ previous: SIMD2<Double>, _ input: SIMD2<Double>, alpha: Double) -> SIMD2<Double> {
        previous + alpha * (input - previous)
    }
}
