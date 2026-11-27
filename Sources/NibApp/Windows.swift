import AppKit
import SwiftUI

/// The settings window. One instance, reused.
final class SettingsWindowController: NSObject, NSWindowDelegate {
    private let model: AppModel
    private var window: NSWindow?

    init(model: AppModel) {
        self.model = model
    }

    func show() {
        if window == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 760, height: 560),
                                  styleMask: [.titled, .closable, .miniaturizable, .resizable],
                                  backing: .buffered, defer: false)
            window.title = "Lax Pen Settings"
            window.contentView = NSHostingView(rootView: SettingsView().environmentObject(model))
            window.contentMinSize = NSSize(width: 680, height: 480)
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.center()
            window.setFrameAutosaveName("NibSettings")
            self.window = window
        }
        model.setLiveUpdates(true)
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        model.setLiveUpdates(false)
    }
}

/// The notebook window.
final class NotebookWindowController: NSObject, NSWindowDelegate {
    private let model: AppModel
    private var window: NSWindow?

    init(model: AppModel) {
        self.model = model
    }

    func show() {
        if window == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1180, height: 860),
                                  styleMask: [.titled, .closable, .miniaturizable, .resizable],
                                  backing: .buffered, defer: false)
            window.title = "Lax Pen Notebook"
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.contentMinSize = NSSize(width: 760, height: 520)
            window.contentView = NSHostingView(rootView: NotebookView(model: model.notebook))
            window.center()
            window.setFrameAutosaveName("LaxPenNotebook")
            self.window = window
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        if let canvas = model.notebook.canvas { window?.makeFirstResponder(canvas) }
    }

    func windowWillClose(_ notification: Notification) {
        model.notebook.canvas?.endText()
        model.notebook.saveNow()
    }
}

/// The Tablet Check window. While it is open, keys and side buttons only report.
final class TabletCheckWindowController: NSObject, NSWindowDelegate {
    private let model: AppModel
    private var window: NSWindow?

    init(model: AppModel) {
        self.model = model
    }

    func show() {
        if window == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 640),
                                  styleMask: [.titled, .closable], backing: .buffered, defer: false)
            window.title = "Lax Pen Tablet Check"
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.contentView = NSHostingView(rootView: TabletCheckView(model: model.check, done: { [weak window] in
                window?.close()
            }).environmentObject(model))
            window.center()
            self.window = window
        }
        model.setChecking(true)
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        model.setChecking(false)
    }
}

/// First-launch window that walks through the Accessibility permission.
final class OnboardingWindowController: NSObject {
    private let model: AppModel
    private let openSettings: () -> Void
    private let openCheck: () -> Void
    private var window: NSWindow?

    init(model: AppModel, openSettings: @escaping () -> Void, openCheck: @escaping () -> Void) {
        self.model = model
        self.openSettings = openSettings
        self.openCheck = openCheck
    }

    func show() {
        if window == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 500, height: 420),
                                  styleMask: [.titled, .closable], backing: .buffered, defer: false)
            window.title = "Welcome to Lax Pen"
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: OnboardingView(
                done: { [weak self] in self?.window?.close() },
                tune: { [weak self] in
                    self?.window?.close()
                    self?.openSettings()
                },
                check: { [weak self] in
                    self?.window?.close()
                    self?.openCheck()
                }
            ).environmentObject(model))
            window.center()
            self.window = window
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}
