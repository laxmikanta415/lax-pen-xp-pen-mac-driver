import AppKit
import NibInk
import QuartzCore

extension InkBackground {
    /// Order the board button cycles through on screen.
    static let boardCycle: [InkBackground] = [.off, .white, .dark, .grid, .ruled, .dotted]

    var next: InkBackground {
        let all = Self.boardCycle
        return all[((all.firstIndex(of: self) ?? 0) + 1) % all.count]
    }

    var boardTitle: String { self == .off ? "No board" : "\(title) board" }
}

/// Draws a page background with the same code as PDF export.
final class BackgroundLayer: CALayer {
    var background: InkBackground = .off {
        didSet { setNeedsDisplay() }
    }

    override func draw(in ctx: CGContext) {
        InkRenderer.drawBackground(background, in: bounds, context: ctx)
    }
}

/// Draws ink with one GPU layer per stroke, so long sessions stay smooth. View coordinates, y up.
class InkCanvasView: NSView {
    private let boardLayer = BackgroundLayer()
    private let strokesLayer = CALayer()
    private let liveLayer = StrokeLayer()
    private let laserLayer = CALayer()
    private let eraserRing = CAShapeLayer()
    private let spotlightLayer = CAShapeLayer()
    private var strokeLayers: [Int: StrokeLayer] = [:]

    static let spotlightRadius: CGFloat = 130

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer = CALayer()
        layer?.masksToBounds = true
        for sub in [boardLayer, strokesLayer, liveLayer, laserLayer, eraserRing, spotlightLayer] as [CALayer] {
            layer?.addSublayer(sub)
        }
        boardLayer.isHidden = true
        boardLayer.needsDisplayOnBoundsChange = true
        boardLayer.contentsScale = NSScreen.main?.backingScaleFactor ?? 2
        eraserRing.fillColor = NSColor(white: 1, alpha: 0.15).cgColor
        eraserRing.strokeColor = NSColor(white: 0.3, alpha: 0.8).cgColor
        eraserRing.lineWidth = 1.5
        eraserRing.isHidden = true
        spotlightLayer.fillRule = .evenOdd
        spotlightLayer.fillColor = NSColor(white: 0, alpha: 0.62).cgColor
        spotlightLayer.isHidden = true
        layoutLayers()
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var isFlipped: Bool { false }

    override func layout() {
        super.layout()
        layoutLayers()
    }

    private func layoutLayers() {
        withoutAnimation {
            for sub in [boardLayer, strokesLayer, liveLayer, laserLayer, eraserRing, spotlightLayer] as [CALayer] {
                sub.frame = bounds
            }
        }
    }

    // MARK: Board

    func setBoard(_ mode: InkBackground) {
        withoutAnimation {
            boardLayer.isHidden = mode == .off
            boardLayer.background = mode
        }
    }

    // MARK: Text editing

    private var textEditor: NSTextView?
    private var textAnchor = CGPoint.zero
    private var textCommit: ((String) -> Void)?

    var isEditingText: Bool { textEditor != nil }

    /// Shows a text box whose top-left corner is at `point`. `commit` receives the text when
    /// editing ends (empty text included, so the caller can discard it).
    func beginText(at point: CGPoint, fontSize: Double, color: InkColor, commit: @escaping (String) -> Void) {
        endText()
        let editor = NSTextView(frame: NSRect(x: point.x, y: point.y - fontSize * 1.5, width: 640, height: fontSize * 1.5))
        editor.font = NSFont.systemFont(ofSize: fontSize)
        editor.textColor = NSColor(calibratedRed: color.red, green: color.green, blue: color.blue, alpha: 1)
        editor.insertionPointColor = editor.textColor ?? .labelColor
        editor.drawsBackground = true
        editor.backgroundColor = NSColor(white: 0.5, alpha: 0.12)
        editor.isRichText = false
        editor.allowsUndo = true
        editor.textContainerInset = .zero
        editor.textContainer?.lineFragmentPadding = 0
        editor.isVerticallyResizable = true
        editor.textContainer?.widthTracksTextView = true
        editor.wantsLayer = true
        editor.layer?.cornerRadius = 4
        editor.delegate = textDelegate
        textDelegate.onChange = { [weak self] in self?.fitText() }
        textDelegate.onEscape = { [weak self] in self?.endText() }
        addSubview(editor)
        textEditor = editor
        textAnchor = point
        textCommit = commit
        window?.makeFirstResponder(editor)
    }

    /// Finishes the text box being typed, if any.
    func endText() {
        guard let editor = textEditor else { return }
        let text = editor.string
        let commit = textCommit
        textEditor = nil
        textCommit = nil
        editor.removeFromSuperview()
        commit?(text)
    }

    private let textDelegate = TextBoxDelegate()

    /// Keeps the box's top edge at the tap point as it grows downward.
    private func fitText() {
        guard let editor = textEditor, let container = editor.textContainer, let manager = editor.layoutManager else { return }
        manager.ensureLayout(for: container)
        let height = max(manager.usedRect(for: container).height, (editor.font?.pointSize ?? 20) * 1.3) + 4
        editor.frame = NSRect(x: textAnchor.x, y: textAnchor.y - height, width: editor.frame.width, height: height)
    }

    // MARK: Strokes

    /// Makes the visible strokes match the document, in its order.
    func show(_ strokes: [InkStroke]) {
        withoutAnimation {
            let ids = Set(strokes.map(\.id))
            for (id, layer) in strokeLayers where !ids.contains(id) {
                layer.removeFromSuperlayer()
                strokeLayers[id] = nil
            }
            for stroke in strokes where strokeLayers[stroke.id] == nil {
                let layer = StrokeLayer()
                layer.frame = bounds
                layer.show(stroke)
                strokeLayers[stroke.id] = layer
            }
            strokesLayer.sublayers = strokes.compactMap { strokeLayers[$0.id] }
        }
    }

    /// Draws the stroke in progress.
    func showLive(_ stroke: InkStroke?) {
        withoutAnimation { liveLayer.show(stroke) }
    }

    /// A laser stroke stays briefly, then fades out and disappears.
    func fadeLaser(_ stroke: InkStroke) {
        let layer = StrokeLayer()
        withoutAnimation {
            layer.frame = bounds
            layer.show(stroke)
            laserLayer.addSublayer(layer)
        }
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 1
        fade.toValue = 0
        fade.beginTime = CACurrentMediaTime() + 0.7
        fade.duration = 0.5
        fade.fillMode = .forwards
        fade.isRemovedOnCompletion = false
        layer.add(fade, forKey: "fade")
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.3) { layer.removeFromSuperlayer() }
    }

    func showEraser(at point: CGPoint?, radius: CGFloat) {
        withoutAnimation {
            guard let point else {
                eraserRing.isHidden = true
                return
            }
            eraserRing.isHidden = false
            eraserRing.path = CGPath(ellipseIn: CGRect(x: point.x - radius, y: point.y - radius,
                                                       width: 2 * radius, height: 2 * radius), transform: nil)
        }
    }

    /// Dims everything except a circle around the point. Nil turns the spotlight off.
    func showSpotlight(at point: CGPoint?) {
        withoutAnimation {
            guard let point else {
                spotlightLayer.isHidden = true
                return
            }
            let path = CGMutablePath()
            path.addRect(bounds)
            let r = Self.spotlightRadius
            path.addEllipse(in: CGRect(x: point.x - r, y: point.y - r, width: 2 * r, height: 2 * r))
            spotlightLayer.path = path
            spotlightLayer.isHidden = false
        }
    }

    private func withoutAnimation(_ body: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        body()
        CATransaction.commit()
    }
}

/// One stroke on screen: a shape layer painted with one colour, or used as the mask of a
/// gradient that runs from the stroke's start to its end. Text is drawn by the shared renderer.
final class StrokeLayer: CALayer {
    private let shape = CAShapeLayer()
    private let gradient = CAGradientLayer()
    private let textLayer = TextStrokeLayer()

    static let highlighterOpacity: Float = 0.4
    static let laserColor = NSColor(calibratedRed: 1, green: 0.15, blue: 0.2, alpha: 1)

    override init() {
        super.init()
        addSublayer(shape)
        addSublayer(gradient)
        addSublayer(textLayer)
        gradient.isHidden = true
        textLayer.isHidden = true
        textLayer.contentsScale = NSScreen.main?.backingScaleFactor ?? 2
    }

    override init(layer: Any) { super.init(layer: layer) }

    required init?(coder: NSCoder) { fatalError("not used") }

    func show(_ stroke: InkStroke?) {
        guard let stroke else {
            shape.path = nil
            gradient.isHidden = true
            textLayer.isHidden = true
            return
        }
        if stroke.tool == .text, let box = stroke.textBounds {
            shape.path = nil
            gradient.isHidden = true
            textLayer.isHidden = false
            textLayer.frame = box
            textLayer.stroke = stroke
            opacity = 1
            return
        }
        textLayer.isHidden = true
        let (path, filled) = InkRenderer.path(for: stroke)
        shape.lineCap = .round
        shape.lineJoin = .round
        opacity = stroke.tool == .highlighter ? Self.highlighterOpacity : 1
        shadowOpacity = 0
        if stroke.tool == .laser {
            shadowColor = Self.laserColor.cgColor
            shadowRadius = 6
            shadowOpacity = 0.9
            shadowOffset = .zero
        }
        let paint = stroke.tool == .laser ? InkPaint.solid(InkColor(red: 1, green: 0.15, blue: 0.2)) : stroke.paint

        if paint.isGradient {
            // The shape becomes the gradient's mask, in the gradient layer's own coordinates.
            let box = path.boundingBoxOfPath.insetBy(dx: -stroke.width - 2, dy: -stroke.width - 2)
            var shift = CGAffineTransform(translationX: -box.minX, y: -box.minY)
            shape.removeFromSuperlayer()
            shape.frame = CGRect(origin: .zero, size: box.size)
            shape.path = path.copy(using: &shift)
            style(shape, filled: filled, width: stroke.width, color: NSColor.white.cgColor)
            gradient.frame = box
            gradient.colors = paint.colors.map(InkRenderer.cgColor)
            let (start, end) = InkRenderer.gradientEnds(stroke, box: box)
            gradient.startPoint = CGPoint(x: (start.x - box.minX) / box.width, y: (start.y - box.minY) / box.height)
            gradient.endPoint = CGPoint(x: (end.x - box.minX) / box.width, y: (end.y - box.minY) / box.height)
            gradient.mask = shape
            gradient.isHidden = false
        } else {
            gradient.mask = nil
            gradient.isHidden = true
            if shape.superlayer == nil { insertSublayer(shape, at: 0) }
            shape.frame = bounds
            shape.path = path
            style(shape, filled: filled, width: stroke.width, color: InkRenderer.cgColor(paint.first))
        }
    }

    override func layoutSublayers() {
        super.layoutSublayers()
        if gradient.isHidden { shape.frame = bounds }
    }

    private func style(_ layer: CAShapeLayer, filled: Bool, width: Double, color: CGColor) {
        if filled {
            layer.fillColor = color
            layer.strokeColor = nil
            layer.lineWidth = 0
        } else {
            layer.fillColor = nil
            layer.strokeColor = color
            layer.lineWidth = width
        }
    }
}

/// A text stroke, drawn by the shared renderer into a layer the size of the text.
final class TextStrokeLayer: CALayer {
    var stroke: InkStroke? { didSet { setNeedsDisplay() } }

    override func draw(in ctx: CGContext) {
        guard let stroke else { return }
        ctx.translateBy(x: -frame.minX, y: -frame.minY)
        InkRenderer.draw(stroke, in: ctx)
    }
}

/// Ends a text box on Escape and reports edits.
final class TextBoxDelegate: NSObject, NSTextViewDelegate {
    var onChange: () -> Void = {}
    var onEscape: () -> Void = {}

    func textDidChange(_ notification: Notification) { onChange() }

    func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        if selector == #selector(NSResponder.cancelOperation(_:)) {
            onEscape()
            return true
        }
        return false
    }
}
