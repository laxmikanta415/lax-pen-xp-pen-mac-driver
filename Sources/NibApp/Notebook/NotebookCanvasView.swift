import AppKit
import NibInk

/// The page you write on. Reads pen pressure from the system's tablet events, so it works with
/// the pen through Lax Pen's driver and with a mouse or trackpad.
final class NotebookCanvasView: InkCanvasView, NSMenuItemValidation {
    private let model: NotebookModel
    private var live: InkStroke?
    private var erasing = false

    init(model: NotebookModel) {
        self.model = model
        super.init(frame: NSRect(origin: .zero, size: model.pageSize))
        layer?.backgroundColor = NSColor.white.cgColor
        layer?.shadowOpacity = 0.25
        layer?.shadowRadius = 8
        layer?.masksToBounds = true
        model.canvas = self
        pageChanged()
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func pageChanged() {
        setBoard(model.background == .off ? .white : model.background)
        showStrokes()
    }

    func showStrokes() {
        show(model.document.strokes)
    }

    // MARK: Pen and mouse

    private func point(_ event: NSEvent) -> CGPoint {
        convert(event.locationInWindow, from: nil)
    }

    /// The pen reports real pressure. A mouse reports 1, which would draw every line at full width.
    private func pressure(_ event: NSEvent) -> Double {
        event.subtype == .tabletPoint ? Double(event.pressure) : 0.5
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        let p = point(event)
        let state = model.state
        switch state.tool {
        case .text:
            if isEditingText {
                endText()
                return
            }
            let size = state.width, paint = state.paint
            beginText(at: p, fontSize: size, color: paint.first) { [weak self] text in
                guard let self, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
                self.model.edit { doc in
                    doc.add(InkStroke(id: doc.makeID(), tool: .text, paint: paint, width: size, text: text,
                                      points: [InkPoint(x: p.x, y: p.y, pressure: 1)]))
                }
            }
        case .eraser:
            erasing = true
            model.beginErase()
            erase(at: p)
        default:
            endText()
            live = InkStroke(id: model.newStrokeID(), tool: state.tool, paint: state.paint, width: state.width,
                             shape: state.tool == .shape ? state.shape : nil)
            extend(p, pressure: pressure(event))
        }
    }

    override func mouseDragged(with event: NSEvent) {
        let p = point(event)
        if erasing {
            erase(at: p)
        } else if live != nil {
            extend(p, pressure: pressure(event))
        }
    }

    override func mouseUp(with event: NSEvent) {
        if erasing {
            erasing = false
            showEraser(at: nil, radius: 0)
            model.endErase()
            return
        }
        guard let stroke = live else { return }
        live = nil
        showLive(nil)
        if stroke.tool == .shape, let a = stroke.points.first, let b = stroke.points.last, hypot(b.x - a.x, b.y - a.y) < 3 {
            return
        }
        model.edit { $0.add(stroke) }
    }

    private func extend(_ p: CGPoint, pressure: Double) {
        guard var stroke = live else { return }
        if stroke.tool == .shape {
            let point = InkPoint(x: p.x, y: p.y, pressure: 1)
            if stroke.points.isEmpty { stroke.points = [point, point] } else { stroke.points[1] = point }
        } else {
            stroke.append(InkPoint(x: p.x, y: p.y, pressure: pressure))
        }
        live = stroke
        showLive(stroke)
    }

    private func erase(at p: CGPoint) {
        showEraser(at: p, radius: InkState.eraserRadius)
        model.erase(at: p, radius: InkState.eraserRadius)
    }

    // MARK: Menu commands (express keys send these shortcuts)

    @objc func undo(_ sender: Any?) {
        model.edit { $0.undo() }
    }

    @objc func redo(_ sender: Any?) {
        model.edit { $0.redo() }
    }

    @objc func zoomIn(_ sender: Any?) { zoom(by: 1.25) }
    @objc func zoomOut(_ sender: Any?) { zoom(by: 0.8) }
    @objc func zoomToActualSize(_ sender: Any?) { enclosingScrollView?.magnification = 1 }

    private func zoom(by factor: CGFloat) {
        guard let scroll = enclosingScrollView else { return }
        scroll.magnification = min(max(scroll.magnification * factor, scroll.minMagnification), scroll.maxMagnification)
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(undo(_:)): return model.document.canUndo
        case #selector(redo(_:)): return model.document.canRedo
        default: return true
        }
    }
}
