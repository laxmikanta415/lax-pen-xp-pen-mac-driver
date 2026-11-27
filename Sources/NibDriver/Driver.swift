import AppKit
import CoreGraphics

/// Wires the tablet, the processing pipeline, the express keys and the event output together.
/// Create and use on the main thread.
public final class Driver {
    public enum Status: Equatable {
        case waitingForTablet
        case active
        case paused
    }

    public private(set) var settings: DriverSettings
    public private(set) var status: Status = .waitingForTablet {
        didSet { if status != oldValue { onStatusChange?(status) } }
    }
    public var onStatusChange: ((Status) -> Void)?
    /// Raw express-key bitmask changes (bit 0 = top key), for live display.
    public var onKeys: ((UInt8) -> Void)?
    /// Every express-key action as it fires, begins or ends. Nib-level actions that the app
    /// performs (next display, key map, settings) arrive here too.
    public var onKeyAction: ((ExpressKeyEngine.Output) -> Void)?
    /// Called for every processed pen report, with the raw sample and the result. 260 times a second.
    public var onFrame: ((PenSample, PenFrame) -> Void)?
    /// Called when the pen leaves range.
    public var onPenLeft: (() -> Void)?
    /// Diagnostics: called when the tip or a side button changes state.
    public var onTransition: ((String) -> Void)?
    /// Diagnostics and errors worth showing.
    public var onLog: ((String) -> Void)?

    /// When set, decides at the start of each stroke whether it goes to Nib's own ink layer
    /// (true) instead of the app under the pen. Ink strokes arrive in `onInkFrame`.
    public var inkRouter: ((CGPoint) -> Bool)?
    /// Frames of an ink stroke. The last frame of a stroke has `tipDown == false`.
    public var onInkFrame: ((PenFrame) -> Void)?
    /// A key profile that replaces the per-app one, for example while Draw Anywhere is on.
    public var keyProfileOverride: String?
    /// Bundle identifier of the app in front, for per-app key profiles.
    public var frontmostApp: () -> String? = { NSWorkspace.shared.frontmostApplication?.bundleIdentifier }

    private var device: TabletDevice!
    private var pipeline: PenPipeline
    private let poster: TabletEventPoster
    private let keys = KeyController()
    private let scroller = KeyScroller()
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    private var lastTransitionState: (tip: Bool, lower: Bool, upper: Bool, rawLower: Bool, rawUpper: Bool)?
    private var paused = false

    /// During the Tablet Check the pen still moves and clicks, but express keys and side buttons
    /// only report what they do, without triggering anything.
    public var isChecking = false {
        didSet {
            poster.sideButtonsEnabled = !isChecking
            keys.releaseAll()
        }
    }
    private var inkStroke = false
    private var lastInkFrame: PenFrame?

    public init(settings: DriverSettings) {
        self.settings = settings
        pipeline = PenPipeline(settings: settings, mapper: Self.mapper(for: settings))
        poster = TabletEventPoster(settings: settings)
        device = TabletDevice { [weak self] event in self?.handle(event) }
        keys.bindings = { [weak self] in
            guard let self, !self.paused, !self.isChecking else { return [] }
            return self.activeKeyProfile.keys
        }
        keys.chords = { [weak self] in
            guard let self, self.settings.pauseChord, !self.isChecking else { return [] }
            return [ExpressKeyEngine.Chord(keys: 0b11, action: .togglePause)]
        }
        keys.onAction = { [weak self] output in self?.perform(output) }
    }

    deinit {
        for (center, observer) in observers { center.removeObserver(observer) }
    }

    /// True when this process may post input events (System Settings > Privacy & Security > Accessibility).
    public static func hasAccessibilityPermission(prompt: Bool) -> Bool {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: prompt] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    public var isTabletConnected: Bool { device.isConnected }

    /// The express-key profile in effect right now.
    public var activeKeyProfile: KeyProfile {
        if let id = keyProfileOverride, let profile = settings.keyProfile(id: id) { return profile }
        return settings.keyProfile(forApp: frontmostApp())
    }

    /// The display the tablet currently maps to, in global points.
    public var mappedScreen: CGRect { pipeline.mapper.screen }

    public func start() {
        observers.append((NotificationCenter.default, NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.refreshMapping() }))
        // After sleep the tablet may come back in standard mode without being re-plugged.
        let workspace = NSWorkspace.shared.notificationCenter
        observers.append((workspace, workspace.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.device.requestVendorMode(now: Clock.now()) }))
        device.start()
    }

    /// Releases the tablet and returns it to standard mode, so the pen keeps working as a basic pointer.
    public func stop() {
        endEverything()
        device.stop()
    }

    /// While paused the pen and keys do nothing, except keys 1 and 2 together to resume
    /// (when that is switched on). Quit Nib to give the tablet back to macOS.
    public var isPaused: Bool {
        get { paused }
        set {
            guard newValue != paused else { return }
            paused = newValue
            if paused { endEverything() }
            status = currentStatus()
        }
    }

    public func update(settings: DriverSettings) {
        self.settings = settings
        pipeline.update(settings: settings, mapper: Self.mapper(for: settings))
        poster.settings = settings
    }

    private func currentStatus() -> Status {
        guard device.isConnected else { return .waitingForTablet }
        return paused ? .paused : .active
    }

    private func endEverything() {
        keys.releaseAll()
        scroller.stop()
        finishInkStroke()
        poster.leaveProximity()
        poster.isPanMode = false
        poster.extraFlags = []
        pipeline.reset()
        pipeline.setPrecision(false)
    }

    private func refreshMapping() {
        pipeline.update(settings: settings, mapper: Self.mapper(for: settings))
        onLog?("Display changed. Mapping to \(pipeline.mapper.screen).")
    }

    static func mapper(for settings: DriverSettings) -> AreaMapper {
        AreaMapper(screen: Displays.bounds(forIndex: settings.displayIndex),
                   keepAspectRatio: settings.keepAspectRatio)
    }

    /// Feeds a raw tablet report through the same path as the real tablet. For automated testing.
    public func inject(_ bytes: [UInt8], at time: Double) {
        handle(DecoV2.parse(bytes), time: time)
    }

    // MARK: Tablet events

    private func handle(_ event: TabletDevice.Event) {
        switch event {
        case .connected:
            status = currentStatus()
            onLog?("Tablet connected. Mapping to \(pipeline.mapper.screen).")
        case .disconnected:
            endEverything()
            status = currentStatus()
            onLog?("Tablet disconnected.")
        case let .failed(message):
            onLog?(message)
        case let .report(report, time):
            handle(report, time: time)
        }
    }

    private func handle(_ report: TabletReport, time: Double) {
        switch report {
        case let .pen(sample):
            process(sample, at: time)
        case let .standardModePen(sample):
            // The tablet lost vendor mode (USB reset, sleep). Keep the pen working and switch back.
            device.requestVendorMode(now: time)
            process(sample, at: time)
        case .penLeft:
            finishInkStroke()
            poster.leaveProximity()
            pipeline.reset()
            onPenLeft?()
            if lastTransitionState != nil { onTransition?("pen left range") }
            lastTransitionState = nil
        case let .keys(mask):
            onKeys?(mask)
            keys.handle(mask: mask, at: time)
        case let .modeAck(mode):
            onLog?(mode == DecoV2.vendorMode ? "Tablet in vendor mode." : "Tablet switched to mode \(mode).")
        case .unknown:
            break
        }
    }

    private func process(_ sample: PenSample, at time: Double) {
        guard !paused else { return }
        let frame = pipeline.process(sample, at: time)
        route(frame)
        onFrame?(sample, frame)
        reportTransition(sample, frame)
    }

    /// Sends a frame to the app under the pen, or to Nib's ink layer for strokes that start on it.
    private func route(_ frame: PenFrame) {
        if !inkStroke, frame.tipDown, !poster.isSystemStrokeActive, !poster.isPanMode,
           let router = inkRouter, router(frame.location) {
            inkStroke = true
        }
        guard inkStroke else {
            poster.handle(frame)
            return
        }
        poster.moveCursor(frame)
        onInkFrame?(frame)
        lastInkFrame = frame
        if !frame.tipDown {
            inkStroke = false
            lastInkFrame = nil
        }
    }

    private func finishInkStroke() {
        guard inkStroke, var last = lastInkFrame else { return }
        last.tipDown = false
        last.pressure = 0
        onInkFrame?(last)
        inkStroke = false
        lastInkFrame = nil
    }

    // MARK: Express keys

    private func perform(_ output: ExpressKeyEngine.Output) {
        switch output {
        case let .begin(.scroll(up)): scroller.start(up: up)
        case .end(.scroll): scroller.stop()
        case .begin(.pan): poster.isPanMode = true
        case .end(.pan): poster.isPanMode = false
        case .begin(.precision): pipeline.setPrecision(true)
        case .end(.precision): pipeline.setPrecision(false)
        case .begin(.hold), .end(.hold): poster.extraFlags = KeyActionPerformer.flags(keys.heldModifiers)
        case .fire(.togglePause): isPaused.toggle()
        default: break
        }
        onKeyAction?(output)
    }

    private func reportTransition(_ sample: PenSample, _ frame: PenFrame) {
        guard let onTransition else { return }
        let state = (tip: frame.tipDown, lower: frame.lowerButton, upper: frame.upperButton,
                     rawLower: sample.lowerButton, rawUpper: sample.upperButton)
        if let last = lastTransitionState,
           last.tip == state.tip, last.lower == state.lower, last.upper == state.upper,
           last.rawLower == state.rawLower, last.rawUpper == state.rawUpper {
            return
        }
        lastTransitionState = state
        onTransition(String(format: "tip=%d lower=%d(raw %d) upper=%d(raw %d) pressure=%d at (%.0f, %.0f)",
                            state.tip ? 1 : 0, state.lower ? 1 : 0, state.rawLower ? 1 : 0,
                            state.upper ? 1 : 0, state.rawUpper ? 1 : 0, sample.pressure,
                            frame.location.x, frame.location.y))
    }
}
