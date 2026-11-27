import AppKit
import Combine
import NibDriver

/// The menu-bar icon and its menu.
final class StatusMenuController: NSObject, NSMenuDelegate {
    private let model: AppModel
    private let openSettings: () -> Void
    private let openOnboarding: () -> Void
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private var subscriptions: Set<AnyCancellable> = []

    init(model: AppModel, openSettings: @escaping () -> Void, openOnboarding: @escaping () -> Void) {
        self.model = model
        self.openSettings = openSettings
        self.openOnboarding = openOnboarding
        super.init()
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        Publishers.CombineLatest(model.$status, model.$hasPermission)
            .receive(on: RunLoop.main)
            .sink { [weak self] status, permission in self?.updateIcon(status: status, permission: permission) }
            .store(in: &subscriptions)
    }

    private func updateIcon(status: Driver.Status, permission: Bool) {
        let symbol: String
        let description: String
        switch (permission, status) {
        case (false, _): symbol = "exclamationmark.triangle"; description = "Lax Pen needs permission"
        case (true, .active): symbol = "pencil.line"; description = "Lax Pen: pen active"
        case (true, .paused): symbol = "pencil.slash"; description = "Lax Pen: paused"
        case (true, .waitingForTablet): symbol = "pencil.slash"; description = "Lax Pen: tablet not connected"
        }
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: description)
        image?.isTemplate = true
        item.button?.image = image
        item.button?.toolTip = description
        // Dim the icon when the pen is not working.
        item.button?.appearsDisabled = !(permission && status == .active)
    }

    /// Rebuilt each time it opens so it always shows the current state.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let header = NSMenuItem(title: statusText, action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)
        menu.addItem(.separator())

        if !model.hasPermission {
            menu.addItem(item("Grant Permission…", #selector(grantPermission)))
        } else {
            let ink = item("Draw Anywhere", #selector(toggleInk), key: "d")
            ink.keyEquivalentModifierMask = [.control, .option]
            ink.state = model.inkVisible ? .on : .off
            menu.addItem(ink)
            let notebook = item("Notebook", #selector(openNotebook), key: "n")
            notebook.keyEquivalentModifierMask = [.control, .option]
            menu.addItem(notebook)
            menu.addItem(item("Show Key Map", #selector(showKeyMap)))
            menu.addItem(.separator())
            let pause = item("Pause Pen", #selector(togglePause))
            pause.state = model.isPaused ? .on : .off
            pause.isEnabled = model.status != .waitingForTablet
            menu.addItem(pause)
        }
        menu.addItem(.separator())
        if model.hasPermission { menu.addItem(item("Tablet Check…", #selector(showCheck))) }
        menu.addItem(item("Settings…", #selector(showSettings), key: ","))
        menu.addItem(item("Quit Lax Pen", #selector(quit), key: "q"))
    }

    private var statusText: String {
        if !model.hasPermission { return "Needs Accessibility permission" }
        switch model.status {
        case .active: return "Deco 01 V2 connected"
        case .paused: return "Paused"
        case .waitingForTablet: return "Tablet not connected"
        }
    }

    private func item(_ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        return item
    }

    @objc private func togglePause() { model.isPaused.toggle() }
    @objc private func toggleInk() { model.toggleDrawAnywhere() }
    @objc private func showKeyMap() { model.showKeyMap() }
    @objc private func openNotebook() { model.openNotebook() }
    @objc private func showSettings() { openSettings() }
    @objc private func showCheck() { model.onOpenCheck?() }
    @objc private func grantPermission() { openOnboarding() }
    @objc private func quit() { NSApp.terminate(nil) }
}
