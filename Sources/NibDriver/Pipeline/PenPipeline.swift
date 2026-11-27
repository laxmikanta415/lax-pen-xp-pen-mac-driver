import CoreGraphics
import Foundation

/// Pen state after Nib's processing, ready to be turned into system events.
public struct PenFrame: Equatable, Sendable {
    public var location: CGPoint
    /// Smoothed position in tablet units (after left-handed rotation).
    public var tabletX: Double
    public var tabletY: Double
    /// 0...1 after threshold, curve and smoothing. 0 when the tip is up.
    public var pressure: Double
    /// -1...1 (tablet reading / 60), positive = top of pen leans right.
    public var tiltX: Double
    /// -1...1, positive = top of pen leans toward the user.
    public var tiltY: Double
    public var tipDown: Bool
    public var lowerButton: Bool
    public var upperButton: Bool
    public var time: Double

    public init(location: CGPoint, tabletX: Double, tabletY: Double, pressure: Double, tiltX: Double,
                tiltY: Double, tipDown: Bool, lowerButton: Bool, upperButton: Bool, time: Double) {
        self.location = location
        self.tabletX = tabletX
        self.tabletY = tabletY
        self.pressure = pressure
        self.tiltX = tiltX
        self.tiltY = tiltY
        self.tipDown = tipDown
        self.lowerButton = lowerButton
        self.upperButton = upperButton
        self.time = time
    }
}

/// Turns raw samples into frames: tip detection with hysteresis, pressure curve,
/// smoothing, side-button guard and area mapping.
public struct PenPipeline: Sendable {
    public private(set) var settings: DriverSettings
    public private(set) var mapper: AreaMapper

    private var tipDown = false
    private var position: OneEuroFilter
    private var pressureFilter: OneEuroFilter
    private var lowerActive = false
    private var upperActive = false
    private var lowerRaw = false
    private var upperRaw = false
    private var lastTablet = SIMD2<Double>(0, 0)
    private var lastLocation = CGPoint.zero
    private var precisionAnchor: (tablet: SIMD2<Double>, screen: CGPoint)?

    static let tiltRange = 60.0

    public init(settings: DriverSettings, mapper: AreaMapper) {
        self.settings = settings
        self.mapper = mapper
        position = OneEuroFilter(minCutoff: settings.positionMinCutoff, beta: settings.smoothingSpeedResponse)
        pressureFilter = OneEuroFilter(minCutoff: settings.pressureMinCutoff,
                                       beta: DriverSettings.pressureSmoothingBeta)
    }

    /// Applies new settings without interrupting a stroke in progress.
    public mutating func update(settings: DriverSettings, mapper: AreaMapper) {
        self.settings = settings
        self.mapper = mapper
        position.minCutoff = settings.positionMinCutoff
        position.beta = settings.smoothingSpeedResponse
        pressureFilter.minCutoff = settings.pressureMinCutoff
    }

    /// While on, the pointer moves at `settings.precisionScale` of normal speed, starting from where it is.
    public mutating func setPrecision(_ on: Bool) {
        precisionAnchor = on ? (lastTablet, lastLocation) : nil
    }

    public var isPrecise: Bool { precisionAnchor != nil }

    /// Call when the pen leaves range, so the next approach starts clean.
    public mutating func reset() {
        tipDown = false
        position.reset()
        pressureFilter.reset()
        lowerActive = false
        upperActive = false
        lowerRaw = false
        upperRaw = false
    }

    public mutating func process(_ raw: PenSample, at time: Double) -> PenFrame {
        let sample = settings.leftHanded ? Self.rotated(raw) : raw

        // Tip with hysteresis, from raw pressure rather than the tablet's tip bit.
        let wasDown = tipDown
        if tipDown {
            if sample.pressure <= settings.tipReleaseThreshold { tipDown = false }
        } else if sample.pressure >= settings.tipThreshold {
            tipDown = true
        }

        // A new stroke starts at the measured pressure, not at the smoothed value of the hover.
        if tipDown && !wasDown { pressureFilter.reset() }
        var pressure = 0.0
        if tipDown {
            let curved = Self.curve(raw: sample.pressure, settings: settings)
            let smoothed = settings.pressureSmoothing ? pressureFilter.filter(curved, at: time) : curved
            pressure = min(max(smoothed, settings.minimumPressureWhileDown), 1)
        }

        lowerActive = guardButton(raw: sample.lowerButton, previousRaw: &lowerRaw, active: lowerActive)
        upperActive = guardButton(raw: sample.upperButton, previousRaw: &upperRaw, active: upperActive)

        let raw = SIMD2(Double(sample.x), Double(sample.y))
        let smoothed: SIMD2<Double>
        if settings.smoothing > 0 {
            smoothed = position.filter(raw, at: time)
        } else {
            // Off means off: no filtering at all, and a clean start if it is switched back on.
            position.reset()
            smoothed = raw
        }
        var location = mapper.map(x: smoothed.x, y: smoothed.y)
        if let anchor = precisionAnchor {
            let scale = mapper.pointsPerUnit
            let factor = settings.precisionScale
            location = mapper.clamp(CGPoint(x: anchor.screen.x + (smoothed.x - anchor.tablet.x) * scale.x * factor,
                                            y: anchor.screen.y + (smoothed.y - anchor.tablet.y) * scale.y * factor))
        }
        lastTablet = smoothed
        lastLocation = location
        return PenFrame(
            location: location,
            tabletX: smoothed.x,
            tabletY: smoothed.y,
            pressure: pressure,
            tiltX: min(max(Double(sample.tiltX) / Self.tiltRange, -1), 1),
            tiltY: min(max(Double(sample.tiltY) / Self.tiltRange, -1), 1),
            tipDown: tipDown,
            lowerButton: lowerActive,
            upperButton: upperActive,
            time: time
        )
    }

    /// Raw pressure to 0...1: starts at the release threshold, reaches 1 at `fullPressureAt`, then the curve.
    public static func curve(raw: Int, settings: DriverSettings) -> Double {
        let floor = Double(settings.tipReleaseThreshold)
        let full = max(settings.fullPressureAt * Double(DecoV2.maxPressure), floor + 1)
        let normalised = min(max((Double(raw) - floor) / (full - floor), 0), 1)
        return pow(normalised, settings.pressureCurve)
    }

    /// Tablet turned 180 degrees: position and tilt flip on both axes.
    static func rotated(_ s: PenSample) -> PenSample {
        var r = s
        r.x = DecoV2.maxX - s.x
        r.y = DecoV2.maxY - s.y
        r.tiltX = -s.tiltX
        r.tiltY = -s.tiltY
        return r
    }

    /// A press counts only if it starts while hovering (when the guard is on). Release always counts.
    private func guardButton(raw: Bool, previousRaw: inout Bool, active: Bool) -> Bool {
        defer { previousRaw = raw }
        if !raw { return false }
        if previousRaw { return active }
        return !(settings.ignoreSideButtonsWhileDrawing && tipDown)
    }
}
