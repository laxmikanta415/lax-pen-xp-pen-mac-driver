import AppKit
import Combine

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var model: AppModel!
    private var statusMenu: StatusMenuController!
    private var settingsWindow: SettingsWindowController!
    private var onboardingWindow: OnboardingWindowController!
    private var checkWindow: TabletCheckWindowController!
    private var notebookWindow: NotebookWindowController!
    private var subscriptions: Set<AnyCancellable> = []
    private var terminationSignal: DispatchSourceSignal?

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let other = otherRunningCopy() {
            // Only one copy can own the tablet.
            other.activate()
            NSApp.terminate(nil)
            return
        }
        NSApp.mainMenu = Self.makeMainMenu()
        // `kill` and logout scripts send SIGTERM. Quit properly so the tablet returns to standard mode.
        signal(SIGTERM, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        source.setEventHandler { NSApp.terminate(nil) }
        source.resume()
        terminationSignal = source

        model = AppModel()
        if SnapshotRenderer.runIfRequested(model: model) {
            NSApp.terminate(nil)
            return
        }
        settingsWindow = SettingsWindowController(model: model)
        checkWindow = TabletCheckWindowController(model: model)
        onboardingWindow = OnboardingWindowController(model: model, openSettings: { [weak self] in
            self?.settingsWindow.show()
        }, openCheck: { [weak self] in
            self?.checkWindow.show()
        })
        model.onOpenCheck = { [weak self] in self?.checkWindow.show() }
        notebookWindow = NotebookWindowController(model: model)
        model.onOpenNotebook = { [weak self] in self?.notebookWindow.show() }
        model.onOpenSettings = { [weak self] in self?.settingsWindow.show() }
        statusMenu = StatusMenuController(model: model, openSettings: { [weak self] in
            self?.settingsWindow.show()
        }, openOnboarding: { [weak self] in
            self?.onboardingWindow.show()
        })

        model.$errorMessage
            .compactMap { $0 }
            .receive(on: RunLoop.main)
            .sink { [weak self] message in self?.showError(message) }
            .store(in: &subscriptions)

        model.start()
        if !model.hasPermission { onboardingWindow.show() }
    }

    func applicationWillTerminate(_ notification: Notification) {
        model?.shutdown()
    }

    /// Clicking the app in Finder again opens Settings, since there is no Dock icon.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        settingsWindow?.show()
        return false
    }

    private func otherRunningCopy() -> NSRunningApplication? {
        guard let id = Bundle.main.bundleIdentifier else { return nil }
        return NSRunningApplication.runningApplications(withBundleIdentifier: id)
            .first { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }
    }

    private func showError(_ message: String) {
        let alert = NSAlert()
        alert.messageText = "Lax Pen"
        alert.informativeText = message
        alert.alertStyle = .warning
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
        model.errorMessage = nil
    }

    /// Not shown for a menu-bar app, but provides Close Window and Quit shortcuts in its windows.
    private static func makeMainMenu() -> NSMenu {
        let main = NSMenu()
        let appItem = NSMenuItem()
        main.addItem(appItem)
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Quit Lax Pen", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        let editItem = NSMenuItem()
        main.addItem(editItem)
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        let redo = edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit
        let viewItem = NSMenuItem()
        main.addItem(viewItem)
        let view = NSMenu(title: "View")
        view.addItem(withTitle: "Zoom In", action: #selector(NotebookCanvasView.zoomIn(_:)), keyEquivalent: "=")
        view.addItem(withTitle: "Zoom Out", action: #selector(NotebookCanvasView.zoomOut(_:)), keyEquivalent: "-")
        view.addItem(withTitle: "Actual Size", action: #selector(NotebookCanvasView.zoomToActualSize(_:)), keyEquivalent: "0")
        viewItem.submenu = view
        let windowItem = NSMenuItem()
        main.addItem(windowItem)
        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowItem.submenu = windowMenu
        return main
    }
}
