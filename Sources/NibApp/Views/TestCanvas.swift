import AppKit
import SwiftUI

/// A scribble area that draws with the pressure apps receive, to feel the settings.
struct TestCanvas: View {
    @State private var clearCount = 0

    var body: some View {
        ZStack(alignment: .topTrailing) {
            CanvasRepresentable(clearCount: clearCount)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(.quaternary))
            Button("Clear") { clearCount += 1 }
                .controlSize(.small)
                .padding(8)
        }
    }
}

struct CanvasRepresentable: NSViewRepresentable {
    let clearCount: Int
    var onStroke: ((Float, Float, Bool) -> Void)?

    func makeNSView(context: Context) -> PressureCanvasView {
        let view = PressureCanvasView()
        view.onStroke = onStroke
        return view
    }

    func updateNSView(_ view: PressureCanvasView, context: Context) {
        if view.clearCount != clearCount {
            view.clearCount = clearCount
            view.clear()
        }
    }
}

final class PressureCanvasView: NSView {
    var clearCount = 0
    /// Called when a stroke ends: lowest and highest pressure seen, and whether it came from a pen.
    var onStroke: ((_ minPressure: Float, _ maxPressure: Float, _ fromPen: Bool) -> Void)?
    private var strokeMin: Float = 1
    private var strokeMax: Float = 0
    private var strokeFromPen = false
    private struct Point { let location: NSPoint; let width: CGFloat }
    private var strokes: [[Point]] = []

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func clear() {
        strokes.removeAll()
        needsDisplay = true
    }

    private func width(_ event: NSEvent) -> CGFloat {
        // Mouse and trackpad report pressure 1 while pressed; the pen reports its real pressure.
        0.6 + CGFloat(event.pressure) * 7
    }

    private func track(_ event: NSEvent) {
        strokeMin = min(strokeMin, event.pressure)
        strokeMax = max(strokeMax, event.pressure)
        if event.subtype == .tabletPoint { strokeFromPen = true }
    }

    override func mouseUp(with event: NSEvent) {
        onStroke?(strokeMin, strokeMax, strokeFromPen)
    }

    override func mouseDown(with event: NSEvent) {
        strokeMin = 1
        strokeMax = 0
        strokeFromPen = false
        track(event)
        strokes.append([Point(location: convert(event.locationInWindow, from: nil), width: width(event))])
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        guard !strokes.isEmpty else { return }
        track(event)
        strokes[strokes.count - 1].append(Point(location: convert(event.locationInWindow, from: nil),
                                                width: width(event)))
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.textBackgroundColor.setFill()
        dirtyRect.fill()
        NSColor.labelColor.setStroke()
        NSColor.labelColor.setFill()
        for stroke in strokes {
            if stroke.count == 1, let p = stroke.first {
                NSBezierPath(ovalIn: NSRect(x: p.location.x - p.width / 2, y: p.location.y - p.width / 2,
                                            width: p.width, height: p.width)).fill()
                continue
            }
            for (a, b) in zip(stroke, stroke.dropFirst()) {
                let path = NSBezierPath()
                path.lineWidth = b.width
                path.lineCapStyle = .round
                path.move(to: a.location)
                path.line(to: b.location)
                path.stroke()
            }
        }
    }
}
