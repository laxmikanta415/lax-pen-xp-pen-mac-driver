import CoreGraphics
import CoreText
import Foundation

/// Shapes for ink strokes. Coordinates are view points with y up.
public enum InkGeometry {
    /// Pen width at a pressure (0...1): a light touch still gives a quarter of the full width.
    public static func width(pressure: Double, base: Double) -> Double {
        base * (0.25 + 0.75 * min(max(pressure, 0), 1))
    }

    /// Distance from a point to the segment a-b.
    public static func distance(_ x: Double, _ y: Double, _ a: InkPoint, _ b: InkPoint) -> Double {
        let dx = b.x - a.x, dy = b.y - a.y
        let lengthSquared = dx * dx + dy * dy
        guard lengthSquared > 0 else { return hypot(x - a.x, y - a.y) }
        let t = min(max(((x - a.x) * dx + (y - a.y) * dy) / lengthSquared, 0), 1)
        return hypot(x - (a.x + t * dx), y - (a.y + t * dy))
    }

    /// A filled outline whose width follows pressure, with round ends. One closed shape, so it
    /// fills cleanly at any opacity.
    public static func outline(_ points: [InkPoint], base: Double) -> CGPath {
        let path = CGMutablePath()
        guard let first = points.first else { return path }
        let widths = points.map { width(pressure: $0.pressure, base: base) / 2 }
        if points.count == 1 || totalLength(points) < 0.5 {
            let r = widths.max() ?? widths[0]
            path.addEllipse(in: CGRect(x: first.x - r, y: first.y - r, width: 2 * r, height: 2 * r))
            return path
        }

        // Left and right edges, offset along the normal of the local direction.
        var left: [CGPoint] = []
        var right: [CGPoint] = []
        var normals: [CGPoint] = []
        for i in points.indices {
            let prev = points[max(i - 1, 0)], next = points[min(i + 1, points.count - 1)]
            var dx = next.x - prev.x, dy = next.y - prev.y
            let length = hypot(dx, dy)
            if length > 0 { dx /= length; dy /= length } else if let last = normals.last {
                dx = last.y; dy = -last.x
            } else {
                dx = 1; dy = 0
            }
            let normal = CGPoint(x: -dy, y: dx)
            normals.append(normal)
            let r = widths[i]
            left.append(CGPoint(x: points[i].x + normal.x * r, y: points[i].y + normal.y * r))
            right.append(CGPoint(x: points[i].x - normal.x * r, y: points[i].y - normal.y * r))
        }

        path.move(to: left[0])
        addSmooth(left, to: path)
        // Round end: from the left edge around the front to the right edge.
        let endAngle = atan2(normals.last!.y, normals.last!.x)
        path.addArc(center: CGPoint(x: points.last!.x, y: points.last!.y), radius: widths.last!,
                    startAngle: endAngle, endAngle: endAngle - .pi, clockwise: true)
        addSmooth(right.reversed(), to: path)
        // Round start: from the right edge around the back to the left edge.
        let startAngle = atan2(normals[0].y, normals[0].x)
        path.addArc(center: CGPoint(x: first.x, y: first.y), radius: widths[0],
                    startAngle: startAngle - .pi, endAngle: startAngle - 2 * .pi, clockwise: true)
        path.closeSubpath()
        return path
    }

    /// A smooth line through the points, for strokes drawn at constant width.
    public static func centerline(_ points: [InkPoint]) -> CGPath {
        let path = CGMutablePath()
        guard let first = points.first else { return path }
        let cgPoints = points.map { CGPoint(x: $0.x, y: $0.y) }
        path.move(to: CGPoint(x: first.x, y: first.y))
        if cgPoints.count == 1 {
            path.addLine(to: CGPoint(x: first.x + 0.01, y: first.y))
            return path
        }
        addSmooth(cgPoints, to: path)
        return path
    }

    /// The path of a shape dragged from `a` to `b`, drawn as a stroked line.
    public static func shapePath(_ shape: InkShape, from a: InkPoint, to b: InkPoint, width: Double) -> CGPath {
        let path = CGMutablePath()
        let p = CGPoint(x: a.x, y: a.y), q = CGPoint(x: b.x, y: b.y)
        let rect = CGRect(x: min(p.x, q.x), y: min(p.y, q.y), width: abs(q.x - p.x), height: abs(q.y - p.y))
        switch shape {
        case .line:
            path.move(to: p)
            path.addLine(to: q)
        case .arrow:
            path.move(to: p)
            path.addLine(to: q)
            let angle = atan2(q.y - p.y, q.x - p.x)
            let head = max(12, width * 4)
            for side in [-1.0, 1.0] {
                let a = angle + .pi + side * .pi / 7
                path.move(to: q)
                path.addLine(to: CGPoint(x: q.x + head * cos(a), y: q.y + head * sin(a)))
            }
        case .rectangle:
            path.addRect(rect)
        case .ellipse:
            path.addEllipse(in: rect)
        }
        return path
    }

    /// The font used for text strokes.
    public static func textFont(size: Double) -> CTFont {
        CTFontCreateUIFontForLanguage(.system, size, nil) ?? CTFontCreateWithName("Helvetica" as CFString, size, nil)
    }

    /// Lines of a text stroke, ready to draw.
    public static func textLines(_ text: String, fontSize: Double) -> [CTLine] {
        let font = textFont(size: fontSize)
        return text.components(separatedBy: "\n").map { line in
            CTLineCreateWithAttributedString(NSAttributedString(
                string: line.isEmpty ? " " : line,
                attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font,
                             // Draw in the context's fill colour, which the renderer sets per stroke.
                             NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true]))
        }
    }

    /// Line height used for text strokes.
    public static func textLineHeight(fontSize: Double) -> Double { fontSize * 1.25 }

    /// Size of a text stroke's block.
    public static func textSize(_ text: String, fontSize: Double) -> CGSize {
        let lines = textLines(text, fontSize: fontSize)
        let width = lines.map { CTLineGetTypographicBounds($0, nil, nil, nil) }.max() ?? 0
        return CGSize(width: ceil(width), height: ceil(Double(lines.count) * textLineHeight(fontSize: fontSize)))
    }

    /// Points along a shape's outline, for erasing and hit tests.
    public static func shapeOutline(_ shape: InkShape, from a: InkPoint, to b: InkPoint) -> [InkPoint] {
        func pt(_ x: Double, _ y: Double) -> InkPoint { InkPoint(x: x, y: y, pressure: 1) }
        let minX = min(a.x, b.x), maxX = max(a.x, b.x), minY = min(a.y, b.y), maxY = max(a.y, b.y)
        switch shape {
        case .line, .arrow:
            return [a, b]
        case .rectangle:
            return [pt(minX, minY), pt(maxX, minY), pt(maxX, maxY), pt(minX, maxY), pt(minX, minY)]
        case .ellipse:
            let cx = (minX + maxX) / 2, cy = (minY + maxY) / 2, rx = (maxX - minX) / 2, ry = (maxY - minY) / 2
            return (0...48).map { i in
                let t = Double(i) / 48 * 2 * .pi
                return pt(cx + rx * cos(t), cy + ry * sin(t))
            }
        }
    }

    /// Quadratic curves through the midpoints, which removes the corners between samples.
    /// Assumes the path's current point is `points[0]` (or connects to it with a line).
    static func addSmooth<S: Collection>(_ points: S, to path: CGMutablePath) where S.Element == CGPoint {
        let p = Array(points)
        guard p.count > 1 else {
            if let only = p.first { path.addLine(to: only) }
            return
        }
        path.addLine(to: p[0])
        if p.count == 2 {
            path.addLine(to: p[1])
            return
        }
        for i in 1..<(p.count - 1) {
            let mid = CGPoint(x: (p[i].x + p[i + 1].x) / 2, y: (p[i].y + p[i + 1].y) / 2)
            path.addQuadCurve(to: mid, control: p[i])
        }
        path.addLine(to: p[p.count - 1])
    }

    static func totalLength(_ points: [InkPoint]) -> Double {
        zip(points, points.dropFirst()).reduce(0) { $0 + hypot($1.1.x - $1.0.x, $1.1.y - $1.0.y) }
    }
}
