import AppKit
import NibInk
import SwiftUI

/// A round pen button that floats above everything. Click it to start or stop Draw Anywhere,
/// drag it to move it. Its position is remembered.
final class PenButtonController {
    var onClick: () -> Void = {}
    private var panel: NSPanel?
    private var host: NSHostingView<PenButtonView>?
    private var active = false
    private var paint = InkPaint.solid(.red)

    static let size: CGFloat = 54
    static let level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 2)
    private static let positionKey = "PenButtonOrigin"

    var isVisible: Bool { panel?.isVisible ?? false }

    /// The button's frame in Cocoa screen coordinates, when shown.
    var frame: NSRect? { isVisible ? panel?.frame : nil }

    func show(near screen: CGRect) {
        let panel = self.panel ?? makePanel()
        self.panel = panel
        panel.setFrameOrigin(savedOrigin() ?? defaultOrigin(screen))
        keepOnScreen(panel)
        panel.orderFrontRegardless()
    }

    func hide() {
        panel?.orderOut(nil)
    }

    func update(active: Bool, paint: InkPaint) {
        self.active = active
        self.paint = paint
        host?.rootView = PenButtonView(active: active, paint: paint)
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: Self.size, height: Self.size),
                            styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = Self.level
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.becomesKeyOnlyIfNeeded = true
        panel.isReleasedWhenClosed = false

        let container = DragClickView(frame: NSRect(x: 0, y: 0, width: Self.size, height: Self.size))
        container.onClick = { [weak self] in self?.onClick() }
        container.onMoved = { [weak self, weak panel] in
            guard let panel else { return }
            self?.keepOnScreen(panel)
            UserDefaults.standard.set(NSStringFromPoint(panel.frame.origin), forKey: Self.positionKey)
        }
        let host = NSHostingView(rootView: PenButtonView(active: active, paint: paint))
        host.frame = container.bounds
        host.autoresizingMask = [.width, .height]
        container.addSubview(host)
        self.host = host
        panel.contentView = container
        return panel
    }

    private func savedOrigin() -> NSPoint? {
        guard let text = UserDefaults.standard.string(forKey: Self.positionKey) else { return nil }
        return NSPointFromString(text)
    }

    /// Right edge, a little above the middle of the screen the tablet maps to.
    private func defaultOrigin(_ screen: CGRect) -> NSPoint {
        let frame = InkOverlayController.cocoaRect(screen)
        return NSPoint(x: frame.maxX - Self.size - 18, y: frame.midY + 40)
    }

    /// Pulls the button back if it ended up off every screen (a display was unplugged, for example).
    private func keepOnScreen(_ panel: NSPanel) {
        let frame = panel.frame
        if NSScreen.screens.contains(where: { $0.visibleFrame.intersects(frame.insetBy(dx: 10, dy: 10)) }) { return }
        guard let main = NSScreen.main?.visibleFrame else { return }
        panel.setFrameOrigin(NSPoint(x: main.maxX - Self.size - 18, y: main.midY))
    }
}

/// Tells a click from a drag. A drag moves the window, a click (moved less than 4 points) calls `onClick`.
final class DragClickView: NSView {
    var onClick: () -> Void = {}
    var onMoved: () -> Void = {}
    private var start: NSPoint?
    private var startOrigin = NSPoint.zero
    private var dragged = false

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// The SwiftUI content only draws; all mouse handling happens here.
    override func hitTest(_ point: NSPoint) -> NSView? {
        frame.contains(point) ? self : nil
    }

    override func mouseDown(with event: NSEvent) {
        start = NSEvent.mouseLocation
        startOrigin = window?.frame.origin ?? .zero
        dragged = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start, let window else { return }
        let now = NSEvent.mouseLocation
        let dx = now.x - start.x, dy = now.y - start.y
        if !dragged && hypot(dx, dy) < 4 { return }
        dragged = true
        window.setFrameOrigin(NSPoint(x: startOrigin.x + dx, y: startOrigin.y + dy))
    }

    override func mouseUp(with event: NSEvent) {
        defer { start = nil }
        if dragged { onMoved() } else { onClick() }
    }
}

struct PenButtonView: View {
    let active: Bool
    let paint: InkPaint

    var body: some View {
        ZStack {
            Circle()
                .fill(active ? Color.accentColor : Color(white: 0.1, opacity: 0.85))
            Circle()
                .stroke(ring, lineWidth: 3.5)
                .padding(3)
            Image(systemName: active ? "xmark" : "pencil.line")
                .font(.system(size: active ? 18 : 21, weight: .semibold))
                .foregroundStyle(.white)
        }
        .padding(2)
        .help(active ? "Stop drawing" : "Draw on screen")
        .accessibilityLabel(active ? "Stop drawing" : "Draw on screen")
    }

    /// The ink colour, or the gradient around the ring.
    private var ring: AnyShapeStyle {
        let colors = paint.colors.map { Color(red: $0.red, green: $0.green, blue: $0.blue) }
        guard colors.count > 1 else { return AnyShapeStyle(colors[0]) }
        return AnyShapeStyle(AngularGradient(colors: colors + [colors[0]], center: .center))
    }
}
