import AppKit
import NibDriver
import SwiftUI

/// Small on-screen messages: the name of a key's action, and the key map card.
final class HUDController {
    private var toastPanel: NSPanel?
    private var toastHide: DispatchWorkItem?
    private var mapPanel: NSPanel?
    private var mapHide: DispatchWorkItem?

    static let level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 3)

    /// Shows a short message near the bottom of the screen (global CG rect).
    func toast(_ text: String, on screen: CGRect) {
        let panel = toastPanel ?? Self.makePanel()
        toastPanel = panel
        let host = NSHostingView(rootView: ToastView(text: text))
        panel.contentView = host
        let size = host.fittingSize
        let frame = InkOverlayController.cocoaRect(screen)
        panel.setFrame(NSRect(x: frame.midX - size.width / 2, y: frame.minY + 90, width: size.width, height: size.height),
                       display: true)
        panel.alphaValue = 1
        panel.orderFrontRegardless()
        toastHide?.cancel()
        let hide = DispatchWorkItem { [weak panel] in
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = 0.25
                panel?.animator().alphaValue = 0
            }, completionHandler: { panel?.orderOut(nil) })
        }
        toastHide = hide
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9, execute: hide)
    }

    /// Shows or hides the card listing what each express key does, beside the tablet's keys.
    func toggleKeyMap(_ profile: KeyProfile, leftHanded: Bool, on screen: CGRect) {
        if let mapPanel, mapPanel.isVisible {
            hideKeyMap()
            return
        }
        let panel = mapPanel ?? Self.makePanel()
        mapPanel = panel
        let host = NSHostingView(rootView: KeyMapView(profile: profile))
        panel.contentView = host
        let size = host.fittingSize
        let frame = InkOverlayController.cocoaRect(screen)
        let x = leftHanded ? frame.maxX - size.width - 24 : frame.minX + 24
        panel.setFrame(NSRect(x: x, y: frame.midY - size.height / 2, width: size.width, height: size.height), display: true)
        panel.alphaValue = 1
        panel.orderFrontRegardless()
        mapHide?.cancel()
        let hide = DispatchWorkItem { [weak self] in self?.hideKeyMap() }
        mapHide = hide
        DispatchQueue.main.asyncAfter(deadline: .now() + 6, execute: hide)
    }

    private func hideKeyMap() {
        mapHide?.cancel()
        mapPanel?.orderOut(nil)
    }

    private static func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.nonactivatingPanel, .borderless],
                            backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = level
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.isReleasedWhenClosed = false
        return panel
    }
}

private struct ToastView: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 20)
            .padding(.vertical, 11)
            .background(Capsule().fill(Color(white: 0.08, opacity: 0.86)))
            .overlay(Capsule().stroke(.white.opacity(0.12)))
            .padding(6)
    }
}

private struct KeyMapView: View {
    let profile: KeyProfile

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(profile.name).font(.system(size: 12, weight: .medium)).foregroundStyle(.white.opacity(0.6))
            ForEach(0..<DecoV2.expressKeyCount, id: \.self) { index in
                if index == 4 { Rectangle().fill(.white.opacity(0.15)).frame(height: 1).padding(.vertical, 3) }
                HStack(spacing: 10) {
                    Text("\(index + 1)")
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .frame(width: 22, height: 22)
                        .background(Circle().fill(.white.opacity(0.18)))
                    Text(profile.keys[index].title).font(.system(size: 15, weight: .medium))
                }
                .foregroundStyle(.white)
            }
        }
        .padding(16)
        .frame(minWidth: 200, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color(white: 0.08, opacity: 0.88)))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(.white.opacity(0.12)))
        .padding(6)
    }
}
