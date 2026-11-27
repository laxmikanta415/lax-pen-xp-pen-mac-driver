import AppKit
import Carbon.HIToolbox
import Combine
import NibDriver
import NibInk
import ServiceManagement

/// Live pen values for the settings window.
struct LiveReading: Equatable {
    /// Raw pressure, 0...1 of the pen's range.
    var rawPressure = 0.0
    /// Pressure sent to apps, 0...1.
    var outputPressure = 0.0
    var tipDown = false
    var inRange = false
    var lowerButton = false
    var upperButton = false
}

/// App state shared by the menu, settings and onboarding windows. Main thread only.
final class AppModel: ObservableObject {
    @Published var settings: DriverSettings {
        didSet {
            guard settings != oldValue else { return }
            driver.update(settings: settings)
            if settings.displayIndex != oldValue.displayIndex { ink.move(to: driver.mappedScreen) }
            if settings.showPenButton != oldValue.showPenButton { refreshPenButton() }
            store?.scheduleSave(settings) { [weak self] error in
                self?.errorMessage = "Could not save settings: \(error.localizedDescription)"
            }
        }
    }
    @Published private(set) var status: Driver.Status = .waitingForTablet
    @Published private(set) var hasPermission: Bool
    @Published private(set) var live = LiveReading()
    @Published private(set) var launchAtLogin = false
    @Published private(set) var launchAtLoginNeedsApproval = false
    @Published var errorMessage: String?
    /// Express keys held right now (bit 0 = top key), for the Keys pane.
    @Published private(set) var liveKeys: UInt8 = 0
    @Published private(set) var inkVisible = false
    /// True while XP-Pen's own driver is running. Two drivers would fight over the tablet.
    @Published private(set) var otherDriverRunning = false
    let check = TabletCheckModel()
    private var checking = false
    private var workspaceObservers: [NSObjectProtocol] = []
    static let otherDriverIDs: Set<String> = ["com.ugee.PenTablet", "com.ugee.PenTabletDriverPro"]

    let driver: Driver
    let ink = InkOverlayController()
    let hud = HUDController()
    let penButton = PenButtonController()
    private var inkStateSubscription: AnyCancellable?
    var onOpenSettings: (() -> Void)?
    var onOpenCheck: (() -> Void)?
    var onOpenNotebook: (() -> Void)?
    private var notebookHotKey: GlobalHotKey?
    /// Created on first use, so the database opens only when the notebook is wanted.
    private(set) lazy var notebook = NotebookModel(folder: Self.dataFolder)

    static var dataFolder: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("Lax Pen", isDirectory: true)
    }
    private var notebookOpened = false

    func openNotebook() {
        notebookOpened = true
        onOpenNotebook?()
    }
    private var drawAnywhereHotKey: GlobalHotKey?
    private let store: SettingsStore?
    private var started = false
    private var latest = LiveReading()
    private var liveTimer: Timer?
    private var permissionTimer: Timer?

    init() {
        var loaded = DriverSettings()
        var startupError: String?
        do {
            let store = try SettingsStore()
            let (settings, error) = store.load()
            loaded = settings
            if let error {
                startupError = "Your saved settings could not be read, so Lax Pen started with defaults. The old file was kept as settings.unreadable.json. (\(error.localizedDescription))"
            }
            self.store = store
        } catch {
            store = nil
            startupError = "Lax Pen cannot save settings: \(error.localizedDescription)"
        }
        settings = loaded
        driver = Driver(settings: loaded)
        hasPermission = Driver.hasAccessibilityPermission(prompt: false)
        errorMessage = startupError
        refreshLaunchAtLogin()

        driver.onStatusChange = { [weak self] in self?.status = $0 }
        driver.onLog = { NSLog("Lax Pen: %@", $0) }
        driver.onFrame = { [weak self] sample, frame in
            if self?.checking == true { self?.check.feed(sample) }
            if self?.ink.isVisible == true { self?.ink.pointerMoved(to: frame.location) }
            self?.latest = LiveReading(
                rawPressure: Double(sample.pressure) / Double(DecoV2.maxPressure),
                outputPressure: frame.pressure, tipDown: frame.tipDown, inRange: true,
                lowerButton: frame.lowerButton, upperButton: frame.upperButton)
        }
        driver.onPenLeft = { [weak self] in self?.latest = LiveReading() }
        driver.onKeys = { [weak self] mask in
            self?.liveKeys = mask
            if self?.checking == true { self?.check.feed(keys: mask) }
        }
        refreshOtherDriver()
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            workspaceObservers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.refreshOtherDriver()
            })
        }
        driver.onKeyAction = { [weak self] in self?.handleKeyAction($0) }
        driver.inkRouter = { [weak self] point in self?.ink.wantsStroke(at: point) ?? false }
        driver.onInkFrame = { [weak self] frame in self?.ink.handle(frame) }
        ink.onVisibilityChange = { [weak self] visible in
            self?.driver.keyProfileOverride = visible ? KeyProfile.drawAnywhereID : nil
            self?.inkVisible = visible
            self?.updatePenButtonLook()
        }
        penButton.onClick = { [weak self] in self?.toggleDrawAnywhere() }
        ink.anchor = { [weak self] in self?.penButton.frame }
        // The button's ring shows the current ink colour.
        inkStateSubscription = ink.state.objectWillChange.sink { [weak self] _ in
            DispatchQueue.main.async { self?.updatePenButtonLook() }
        }
        ink.onMessage = { [weak self] message in self?.hint(message, force: true) }
        // Control-Option-D toggles Draw Anywhere from the keyboard.
        drawAnywhereHotKey = GlobalHotKey(keyCode: kVK_ANSI_D, modifiers: controlKey | optionKey) { [weak self] in
            self?.toggleDrawAnywhere()
        }
        // Control-Option-N opens the notebook.
        notebookHotKey = GlobalHotKey(keyCode: kVK_ANSI_N, modifiers: controlKey | optionKey) { [weak self] in
            self?.openNotebook()
        }
    }

    // MARK: Draw Anywhere and express keys

    deinit {
        for observer in workspaceObservers { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
    }

    private func refreshOtherDriver() {
        otherDriverRunning = NSWorkspace.shared.runningApplications.contains {
            $0.bundleIdentifier.map(Self.otherDriverIDs.contains) ?? false
        }
    }

    // MARK: Tablet Check

    func setChecking(_ on: Bool) {
        checking = on
        driver.isChecking = on
        if on {
            if ink.isVisible { ink.hide() }
            check.start()
        } else {
            check.stop()
        }
    }

    private func refreshPenButton() {
        if settings.showPenButton && hasPermission {
            penButton.show(near: driver.mappedScreen)
            updatePenButtonLook()
        } else {
            penButton.hide()
        }
        ink.state.penButtonShown = penButton.isVisible
    }

    private func updatePenButtonLook() {
        penButton.update(active: ink.isVisible, paint: ink.state.paint)
    }

    func toggleDrawAnywhere() {
        ink.toggle(on: driver.mappedScreen)
    }

    func showKeyMap() {
        hud.toggleKeyMap(driver.activeKeyProfile, leftHanded: settings.leftHanded, on: driver.mappedScreen)
    }

    private func hint(_ text: String, force: Bool = false) {
        guard force || settings.showKeyHints else { return }
        hud.toast(text, on: driver.mappedScreen)
    }

    private func handleKeyAction(_ output: ExpressKeyEngine.Output) {
        switch output {
        case let .begin(action):
            if action == .inkEraser { ink.setTemporaryEraser(true) }
            hint(action.title)
        case let .end(action):
            if action == .inkEraser { ink.setTemporaryEraser(false) }
        case let .fire(action):
            if let text = perform(action) { hint(text) }
        }
    }

    /// Runs Nib-level actions. Returns the text to show, or nil for none.
    private func perform(_ action: KeyAction) -> String? {
        switch action {
        case .toggleInk:
            toggleDrawAnywhere()
            return ink.isVisible ? "Draw Anywhere on" : "Draw Anywhere off"
        case .inkUndo:
            ink.undo()
        case .inkRedo:
            ink.redo()
        case .inkNextTool:
            return ink.nextTool()
        case .inkNextColor:
            return ink.nextColor()
        case .inkClear:
            ink.clear()
        case .inkBoard:
            return ink.nextBoard()
        case .nextDisplay:
            let displays = Displays.all()
            guard displays.count > 1 else { return "Only one screen" }
            let next = (settings.displayIndex + 1) % displays.count
            settings.displayIndex = next
            return displays[next].name
        case .showKeyMap:
            showKeyMap()
            return nil
        case .openSettings:
            onOpenSettings?()
            return nil
        case .openNotebook:
            openNotebook()
            return nil
        case .togglePause:
            return driver.isPaused ? "Pen paused (keys 1 + 2 to resume)" : "Pen resumed"
        default:
            break
        }
        return action.title
    }

    /// Starts the driver once Accessibility is granted. Until then, checks once a second.
    func start() {
        if hasPermission {
            startDriver()
        } else {
            permissionTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
                self?.checkPermission()
            }
        }
    }

    func requestPermission() {
        hasPermission = Driver.hasAccessibilityPermission(prompt: true)
        if hasPermission { startDriver() }
    }

    func openAccessibilitySettings() {
        let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!
        NSWorkspace.shared.open(url)
    }

    private func checkPermission() {
        hasPermission = Driver.hasAccessibilityPermission(prompt: false)
        if hasPermission { startDriver() }
    }

    private func startDriver() {
        permissionTimer?.invalidate()
        permissionTimer = nil
        guard !started else { return }
        started = true
        driver.start()
        status = driver.status
        refreshPenButton()
        ReplayRunner.runIfRequested(driver: driver)
    }

    func shutdown() {
        store?.flush()
        if notebookOpened { notebook.saveNow() }
        if started { driver.stop() }
    }

    // MARK: Pause

    var isPaused: Bool {
        get { status == .paused }
        set {
            driver.isPaused = newValue
            status = driver.status
        }
    }

    // MARK: Live readings (only while a window shows them)

    func setLiveUpdates(_ on: Bool) {
        liveTimer?.invalidate()
        liveTimer = nil
        guard on else { return }
        liveTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
            guard let self, self.live != self.latest else { return }
            self.live = self.latest
        }
    }

    // MARK: Launch at login

    func setLaunchAtLogin(_ on: Bool) {
        do {
            if on {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            errorMessage = "Could not change the login item: \(error.localizedDescription)"
        }
        refreshLaunchAtLogin()
    }

    private func refreshLaunchAtLogin() {
        let status = SMAppService.mainApp.status
        launchAtLogin = status == .enabled
        launchAtLoginNeedsApproval = status == .requiresApproval
    }

    // MARK: Import, export, reset

    func exportSettings(to url: URL) {
        do {
            try settings.encoded().write(to: url, options: .atomic)
        } catch {
            errorMessage = "Could not export settings: \(error.localizedDescription)"
        }
    }

    func importSettings(from url: URL) {
        do {
            settings = try DriverSettings.decode(Data(contentsOf: url))
        } catch {
            errorMessage = "That file is not a Lax Pen settings file: \(error.localizedDescription)"
        }
    }

    func resetSettings() {
        settings = DriverSettings()
    }
}
