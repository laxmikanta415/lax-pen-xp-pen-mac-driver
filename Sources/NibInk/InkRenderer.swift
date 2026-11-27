import CoreGraphics
import CoreText
import Foundation

/// A page or board background.
public enum InkBackground: String, Codable, CaseIterable, Sendable {
    case off, white, dark, grid, ruled, dotted

    public var title: String {
        switch self {
        case .off: return "No board"
        case .white: return "Blank"
        case .dark: return "Dark"
        case .grid: return "Grid"
        case .ruled: return "Ruled"
        case .dotted: return "Dotted"
        }
    }

    public var isDark: Bool { self == .dark }

    public static let spacing: CGFloat = 32
}

/// Draws ink with Core Graphics: for PDF export and page thumbnails. Coordinates are y-up points.
public enum InkRenderer {
    public static func drawBackground(_ background: InkBackground, in rect: CGRect, context ctx: CGContext) {
        guard background != .off else { return }
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.setFillColor(background.isDark ? CGColor(gray: 0.12, alpha: 1) : CGColor(gray: 1, alpha: 1))
        ctx.fill(rect)
        let s = InkBackground.spacing
        let line = CGColor(red: 0.35, green: 0.55, blue: 0.9, alpha: 0.28)
        switch background {
        case .grid:
            ctx.setStrokeColor(line)
            ctx.setLineWidth(1)
            var x = rect.minX + s
            while x < rect.maxX { ctx.move(to: CGPoint(x: x, y: rect.minY)); ctx.addLine(to: CGPoint(x: x, y: rect.maxY)); x += s }
            var y = rect.minY + s
            while y < rect.maxY { ctx.move(to: CGPoint(x: rect.minX, y: y)); ctx.addLine(to: CGPoint(x: rect.maxX, y: y)); y += s }
            ctx.strokePath()
        case .ruled:
            ctx.setStrokeColor(line)
            ctx.setLineWidth(1)
            // Lines from the top down, leaving a header band, plus a red margin.
            var y = rect.maxY - s * 3
            while y > rect.minY + s { ctx.move(to: CGPoint(x: rect.minX, y: y)); ctx.addLine(to: CGPoint(x: rect.maxX, y: y)); y -= s }
            ctx.strokePath()
            ctx.setStrokeColor(CGColor(red: 0.9, green: 0.3, blue: 0.3, alpha: 0.35))
            ctx.move(to: CGPoint(x: rect.minX + s * 2.5, y: rect.minY))
            ctx.addLine(to: CGPoint(x: rect.minX + s * 2.5, y: rect.maxY))
            ctx.strokePath()
        case .dotted:
            ctx.setFillColor(CGColor(red: 0.35, green: 0.45, blue: 0.6, alpha: 0.45))
            var x = rect.minX + s
            while x < rect.maxX {
                var y = rect.minY + s
                while y < rect.maxY { ctx.fillEllipse(in: CGRect(x: x - 1.25, y: y - 1.25, width: 2.5, height: 2.5)); y += s }
                x += s
            }
        default:
            break
        }
    }

    public static func draw(_ strokes: [InkStroke], in ctx: CGContext) {
        for stroke in strokes { draw(stroke, in: ctx) }
    }

    public static func draw(_ stroke: InkStroke, in ctx: CGContext) {
        guard stroke.tool != .laser else { return }
        ctx.saveGState()
        defer { ctx.restoreGState() }
        if stroke.tool == .highlighter { ctx.setAlpha(0.4) }
        if stroke.tool == .text {
            drawText(stroke, in: ctx)
            return
        }
        let (path, filled) = self.path(for: stroke)
        ctx.addPath(path)
        if !filled {
            ctx.setLineWidth(stroke.width)
            ctx.setLineCap(.round)
            ctx.setLineJoin(.round)
            ctx.replacePathWithStrokedPath()
        }
        if stroke.paint.isGradient {
            ctx.clip()
            drawGradient(stroke.paint, for: stroke, box: path.boundingBoxOfPath.insetBy(dx: -stroke.width, dy: -stroke.width), in: ctx)
        } else {
            ctx.setFillColor(cgColor(stroke.paint.first))
            ctx.fillPath()
        }
    }

    /// The stroke's path, and whether it is filled (pen outline) or stroked.
    public static func path(for stroke: InkStroke) -> (CGPath, Bool) {
        if let kind = stroke.shape, let a = stroke.points.first, let b = stroke.points.last {
            return (InkGeometry.shapePath(kind, from: a, to: b, width: stroke.width), false)
        }
        switch stroke.tool {
        case .highlighter, .laser: return (InkGeometry.centerline(stroke.points), false)
        default: return (InkGeometry.outline(stroke.points, base: stroke.width), true)
        }
    }

    /// Gradient direction: from the stroke's first point to its last, or corner to corner.
    public static func gradientEnds(_ stroke: InkStroke, box: CGRect) -> (CGPoint, CGPoint) {
        if let a = stroke.points.first, let b = stroke.points.last, stroke.text == nil, hypot(b.x - a.x, b.y - a.y) > 20 {
            return (CGPoint(x: a.x, y: a.y), CGPoint(x: b.x, y: b.y))
        }
        return (CGPoint(x: box.minX, y: box.minY), CGPoint(x: box.maxX, y: box.maxY))
    }

    private static func drawGradient(_ paint: InkPaint, for stroke: InkStroke, box: CGRect, in ctx: CGContext) {
        let colors = paint.colors.map(cgColor) as CFArray
        guard let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors, locations: nil) else { return }
        let (start, end) = gradientEnds(stroke, box: box)
        ctx.drawLinearGradient(gradient, start: start, end: end, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }

    private static func drawText(_ stroke: InkStroke, in ctx: CGContext) {
        guard let text = stroke.text, let origin = stroke.points.first, let box = stroke.textBounds else { return }
        let lineHeight = InkGeometry.textLineHeight(fontSize: stroke.width)
        let font = InkGeometry.textFont(size: stroke.width)
        let ascent = CTFontGetAscent(font)
        if stroke.paint.isGradient {
            // Text as a clip, then the gradient through it.
            ctx.saveGState()
            ctx.setTextDrawingMode(.clip)
        } else {
            ctx.setFillColor(cgColor(stroke.paint.first))
        }
        for (i, line) in InkGeometry.textLines(text, fontSize: stroke.width).enumerated() {
            ctx.textPosition = CGPoint(x: origin.x, y: origin.y - ascent - Double(i) * lineHeight)
            CTLineDraw(line, ctx)
        }
        if stroke.paint.isGradient {
            drawGradient(stroke.paint, for: stroke, box: box, in: ctx)
            ctx.restoreGState()
        }
    }

    public static func cgColor(_ c: InkColor) -> CGColor {
        CGColor(red: c.red, green: c.green, blue: c.blue, alpha: 1)
    }

    /// A one-page PDF of a page: background, then strokes. `size` is the page size in points.
    public static func pdfData(pages: [(background: InkBackground, strokes: [InkStroke])], size: CGSize) -> Data {
        let data = NSMutableData()
        var box = CGRect(origin: .zero, size: size)
        guard let consumer = CGDataConsumer(data: data), let ctx = CGContext(consumer: consumer, mediaBox: &box, nil) else {
            return Data()
        }
        for page in pages {
            ctx.beginPDFPage(nil)
            drawBackground(page.background == .off ? .white : page.background, in: box, context: ctx)
            draw(page.strokes, in: ctx)
            ctx.endPDFPage()
        }
        ctx.closePDF()
        return data as Data
    }
}
