import Foundation

public enum InkTool: String, Codable, CaseIterable, Sendable {
    /// Ink stays visible, the pen controls apps.
    case pointer
    case pen
    case highlighter
    /// Draws a glowing line that fades away by itself.
    case laser
    case eraser
    /// Straight line, arrow, rectangle or ellipse.
    case shape
    /// Dims the screen except a circle around the pen.
    case spotlight
    /// Typed text placed where the pen taps.
    case text
    /// Magnifies the screen around the pen.
    case lens

    public var title: String {
        switch self {
        case .pointer: return "Pointer"
        case .pen: return "Pen"
        case .highlighter: return "Highlighter"
        case .laser: return "Laser"
        case .eraser: return "Eraser"
        case .shape: return "Shapes"
        case .spotlight: return "Spotlight"
        case .text: return "Text"
        case .lens: return "Zoom lens"
        }
    }

    /// Tools that leave strokes in the document.
    public var keepsInk: Bool { self == .pen || self == .highlighter || self == .shape || self == .text }
}

public enum InkShape: String, Codable, CaseIterable, Sendable {
    case line, arrow, rectangle, ellipse

    public var title: String {
        switch self {
        case .line: return "Line"
        case .arrow: return "Arrow"
        case .rectangle: return "Rectangle"
        case .ellipse: return "Ellipse"
        }
    }
}

public struct InkColor: Codable, Hashable, Sendable {
    public var red: Double
    public var green: Double
    public var blue: Double

    public init(red: Double, green: Double, blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    public static let black = InkColor(red: 0.08, green: 0.08, blue: 0.09)
    public static let white = InkColor(red: 1, green: 1, blue: 1)
    public static let red = InkColor(red: 0.90, green: 0.16, blue: 0.20)
    public static let blue = InkColor(red: 0.12, green: 0.42, blue: 0.95)
    public static let green = InkColor(red: 0.13, green: 0.66, blue: 0.30)
    public static let yellow = InkColor(red: 1.0, green: 0.84, blue: 0.0)

    public static let orange = InkColor(red: 1.0, green: 0.55, blue: 0.1)
    public static let purple = InkColor(red: 0.58, green: 0.3, blue: 0.95)
    public static let pink = InkColor(red: 1.0, green: 0.35, blue: 0.65)
    public static let teal = InkColor(red: 0.1, green: 0.72, blue: 0.75)
    public static let brown = InkColor(red: 0.55, green: 0.36, blue: 0.2)
    public static let gray = InkColor(red: 0.55, green: 0.55, blue: 0.58)

    /// The quick colours on the toolbar.
    public static let palette: [InkColor] = [.red, .blue, .green, .yellow, .black, .white]
    /// The full set in the colour panel.
    public static let extended: [InkColor] = palette + [.orange, .purple, .pink, .teal, .brown, .gray]

    public var hex: String {
        String(format: "#%02X%02X%02X", Int(red * 255), Int(green * 255), Int(blue * 255))
    }
}

/// What a stroke is painted with: one colour, or a gradient through several colours from the
/// stroke's start to its end.
public struct InkPaint: Codable, Hashable, Sendable {
    public var colors: [InkColor]

    public init(_ colors: [InkColor]) {
        self.colors = colors.isEmpty ? [.black] : colors
    }

    public static func solid(_ color: InkColor) -> InkPaint { InkPaint([color]) }

    public var isGradient: Bool { colors.count > 1 }
    public var first: InkColor { colors[0] }

    public static let gradients: [(name: String, paint: InkPaint)] = [
        ("Rainbow", InkPaint([.red, .orange, .yellow, .green, .blue, .purple])),
        ("Sunset", InkPaint([InkColor(red: 1, green: 0.42, blue: 0.2), InkColor(red: 0.93, green: 0.2, blue: 0.55)])),
        ("Ocean", InkPaint([InkColor(red: 0.0, green: 0.78, blue: 0.9), InkColor(red: 0.18, green: 0.3, blue: 0.95)])),
        ("Forest", InkPaint([InkColor(red: 0.6, green: 0.85, blue: 0.2), InkColor(red: 0.05, green: 0.5, blue: 0.35)])),
        ("Fire", InkPaint([InkColor(red: 1, green: 0.85, blue: 0.1), InkColor(red: 0.95, green: 0.15, blue: 0.1)])),
        ("Galaxy", InkPaint([InkColor(red: 0.95, green: 0.4, blue: 0.9), InkColor(red: 0.35, green: 0.2, blue: 0.85),
                             InkColor(red: 0.1, green: 0.6, blue: 0.95)])),
    ]
}

/// A point in view coordinates (points, y up) with the pen pressure at that point.
public struct InkPoint: Codable, Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var pressure: Double

    public init(x: Double, y: Double, pressure: Double) {
        self.x = x
        self.y = y
        self.pressure = pressure
    }
}

public struct InkStroke: Codable, Equatable, Identifiable, Sendable {
    public var id: Int
    public var tool: InkTool
    public var paint: InkPaint
    /// For the shape tool. `points` then holds the drag start and end.
    public var shape: InkShape?
    /// For the text tool. `points[0]` is the top-left corner and `width` the font size.
    public var text: String?
    /// Width at full pressure (pen) or constant width (highlighter), in points.
    public var width: Double
    public var points: [InkPoint]

    public init(id: Int, tool: InkTool, paint: InkPaint, width: Double, shape: InkShape? = nil, text: String? = nil,
                points: [InkPoint] = []) {
        self.id = id
        self.tool = tool
        self.paint = paint
        self.shape = shape
        self.text = text
        self.width = width
        self.points = points
    }

    /// Adds a point unless it is closer than `minimumSpacing` to the last one. Returns true when added.
    @discardableResult
    public mutating func append(_ point: InkPoint, minimumSpacing: Double = 0.5) -> Bool {
        if let last = points.last {
            let d = hypot(point.x - last.x, point.y - last.y)
            if d < minimumSpacing {
                // Keep the latest pressure so the stroke end reflects the lift.
                points[points.count - 1].pressure = point.pressure
                return false
            }
        }
        points.append(point)
        return true
    }

    /// True when a circle of `radius` around the point touches the stroke.
    public func isHit(x: Double, y: Double, radius: Double) -> Bool {
        if let box = textBounds {
            return box.insetBy(dx: -radius, dy: -radius).contains(CGPoint(x: x, y: y))
        }
        let reach = radius + (tool == .pen ? InkGeometry.width(pressure: 1, base: width) / 2 : width / 2)
        let line = outlinePoints
        guard let first = line.first else { return false }
        if line.count == 1 { return hypot(x - first.x, y - first.y) <= reach }
        for (a, b) in zip(line, line.dropFirst()) where InkGeometry.distance(x, y, a, b) <= reach {
            return true
        }
        return false
    }

    /// The area a text stroke covers, in view coordinates (y up). Nil for other strokes.
    public var textBounds: CGRect? {
        guard let text, let origin = points.first else { return nil }
        let size = InkGeometry.textSize(text, fontSize: width)
        return CGRect(x: origin.x, y: origin.y - size.height, width: size.width, height: size.height)
    }

    /// The line the stroke follows: its points, or the outline of its shape.
    public var outlinePoints: [InkPoint] {
        guard let shape, let a = points.first, let b = points.last else { return points }
        return InkGeometry.shapeOutline(shape, from: a, to: b)
    }
}

/// The strokes on one ink layer, with undo and redo.
public struct InkDocument: Sendable {
    public private(set) var strokes: [InkStroke] = []
    private var undoStack: [Change] = []
    private var redoStack: [Change] = []
    /// The strokes as they were when the current eraser gesture started.
    private var eraseSnapshot: [InkStroke]?
    private var nextID = 1

    private enum Change: Sendable {
        case add(InkStroke)
        /// Strokes removed, with the positions they had, in ascending order.
        case remove([Int: InkStroke])
    }

    public init() {}

    /// A document that starts with saved strokes. New strokes get ids above the saved ones.
    public init(strokes: [InkStroke]) {
        self.strokes = strokes
        nextID = (strokes.map(\.id).max() ?? 0) + 1
    }

    public var canUndo: Bool { !undoStack.isEmpty }
    public var canRedo: Bool { !redoStack.isEmpty }
    public var isEmpty: Bool { strokes.isEmpty }

    public mutating func makeID() -> Int {
        defer { nextID += 1 }
        return nextID
    }

    public mutating func add(_ stroke: InkStroke) {
        guard !stroke.points.isEmpty else { return }
        strokes.append(stroke)
        undoStack.append(.add(stroke))
        redoStack.removeAll()
    }

    /// Starts an eraser gesture. Everything it removes undoes as one step.
    public mutating func beginErase() {
        eraseSnapshot = strokes
    }

    /// Removes strokes touched at a point. Returns the removed ids.
    @discardableResult
    public mutating func erase(x: Double, y: Double, radius: Double) -> [Int] {
        let before = strokes
        strokes.removeAll { $0.isHit(x: x, y: y, radius: radius) }
        guard strokes.count != before.count else { return [] }
        let kept = Set(strokes.map(\.id))
        let removed = Self.removedPositions(from: before, kept: kept)
        if eraseSnapshot == nil {
            undoStack.append(.remove(removed))
            redoStack.removeAll()
        }
        return removed.values.map(\.id)
    }

    public mutating func endErase() {
        guard let snapshot = eraseSnapshot else { return }
        eraseSnapshot = nil
        let removed = Self.removedPositions(from: snapshot, kept: Set(strokes.map(\.id)))
        guard !removed.isEmpty else { return }
        undoStack.append(.remove(removed))
        redoStack.removeAll()
    }

    public mutating func clear() {
        guard !strokes.isEmpty else { return }
        var all: [Int: InkStroke] = [:]
        for (i, s) in strokes.enumerated() { all[i] = s }
        strokes.removeAll()
        undoStack.append(.remove(all))
        redoStack.removeAll()
    }

    @discardableResult
    public mutating func undo() -> Bool {
        guard let change = undoStack.popLast() else { return false }
        switch change {
        case let .add(stroke):
            strokes.removeAll { $0.id == stroke.id }
        case let .remove(removed):
            for index in removed.keys.sorted() {
                strokes.insert(removed[index]!, at: min(index, strokes.count))
            }
        }
        redoStack.append(change)
        return true
    }

    @discardableResult
    public mutating func redo() -> Bool {
        guard let change = redoStack.popLast() else { return false }
        switch change {
        case let .add(stroke):
            strokes.append(stroke)
        case let .remove(removed):
            let ids = Set(removed.values.map(\.id))
            strokes.removeAll { ids.contains($0.id) }
        }
        undoStack.append(change)
        return true
    }

    /// Strokes from `list` that are not kept, keyed by their position in `list`. Re-inserting
    /// them in ascending position order restores `list` exactly.
    private static func removedPositions(from list: [InkStroke], kept: Set<Int>) -> [Int: InkStroke] {
        var result: [Int: InkStroke] = [:]
        for (index, stroke) in list.enumerated() where !kept.contains(stroke.id) { result[index] = stroke }
        return result
    }
}
