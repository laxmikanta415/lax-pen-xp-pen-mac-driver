import AppKit
import Combine
import NibDriver
import NibInk
import SwiftUI

/// Toolbar-visible state of Draw Anywhere. Colours, width and shape are remembered between launches.
final class InkState: ObservableObject {
    @Published var tool: InkTool = .pen
    /// Paint per tool family: the pen (also used by shapes) and the highlighter.
    @Published var paints: [String: InkPaint] { didSet { save() } }
    @Published var widthIndex: Int { didSet { save() } }
    @Published var shape: InkShape { didSet { save() } }
    /// Colours picked with the colour wheel, newest first.
    @Published var recentColors: [InkColor] { didSet { save() } }
    @Published var showPaints = false
    /// True while the floating pen button is on screen; it then is the only close control.
    @Published var penButtonShown = false
    @Published var board: InkBackground = .off
    @Published var canUndo = false
    @Published var canRedo = false
    @Published var hasInk = false

    static let penWidths: [Double] = [2.5, 4.5, 8]
    static let highlighterWidths: [Double] = [10, 18, 30]
    static let laserWidth = 5.0
    static let textSizes: [Double] = [20, 30, 46]
    static let lensZooms: [Double] = [1.5, 2, 3]
    static let eraserRadius = 10.0
    private let defaultsKey: String

    private struct Saved: Codable {
        var paints: [String: InkPaint]
        var widthIndex: Int
        var shape: InkShape
        var recentColors: [InkColor]
    }

    /// `defaultsKey` keeps Draw Anywhere and the notebook remembering their own choices.
    init(defaultsKey: String = "InkState") {
        self.defaultsKey = defaultsKey
        let saved = UserDefaults.standard.data(forKey: defaultsKey)
            .flatMap { try? JSONDecoder().decode(Saved.self, from: $0) } // Unreadable saved state falls back to defaults by design.
        paints = saved?.paints ?? ["pen": .solid(.red), "highlighter": .solid(.yellow)]
        widthIndex = min(max(saved?.widthIndex ?? 1, 0), 2)
        shape = saved?.shape ?? .arrow
        recentColors = saved?.recentColors ?? []
    }

    private func save() {
        let saved = Saved(paints: paints, widthIndex: widthIndex, shape: shape, recentColors: recentColors)
        if let data = try? JSONEncoder().encode(saved) { // Encoding plain value types cannot fail.
            UserDefaults.standard.set(data, forKey: defaultsKey)
        }
    }

    /// "highlighter" for the highlighter, "pen" for every other tool.
    var paintKey: String { tool == .highlighter ? "highlighter" : "pen" }

    var paint: InkPaint {
        get { paints[paintKey] ?? .solid(.red) }
        set { paints[paintKey] = newValue }
    }

    var width: Double {
        switch tool {
        case .highlighter: return Self.highlighterWidths[widthIndex]
        case .laser: return Self.laserWidth
        case .text: return Self.textSizes[widthIndex]
        default: return Self.penWidths[widthIndex]
        }
    }

    /// Remembers a colour picked with the colour wheel.
    func addRecent(_ color: InkColor) {
        recentColors = Array(([color] + recentColors.filter { $0 != color }).prefix(6))
    }
}

/// Draw Anywhere: a see-through ink layer over the screen the tablet maps to, plus its toolbar.
/// Pen strokes reach it straight from the driver; the mouse and trackpad keep working underneath.
final class InkOverlayController {
    let state = InkState()
    private(set) var isVisible = false
    /// Called when visibility changes, so key profiles and the menu can follow.
    var onVisibilityChange: ((Bool) -> Void)?
    var onMessage: ((String) -> Void)?
    /// Where the floating pen button is (Cocoa coordinates). The toolbar opens beside it.
    var anchor: () -> NSRect? = { nil }

    private var document = InkDocument()
    private var live: InkStroke?
    private var erasing = false
    private var toolBeforeEraser: InkTool?
    private var lastPointer: CGPoint?
    private var textTap = false
    /// The app that was in front before a text box took the keyboard.
    private var appBeforeText: NSRunningApplication?
    let lens = LensController()
    private var inkWindow: NSWindow?
    private var canvas: InkCanvasView?
    private var toolbar: NSPanel?
    private var screenRect = CGRect.zero // global CG coordinates (top-left origin)
    private var subscriptions: Set<AnyCancellable> = []

    static let inkLevel = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
    static let toolbarLevel = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 2)

    init() {
        state.$board
            .sink { [weak self] mode in self?.applyBoard(mode) }
            .store(in: &subscriptions)
        state.$showPaints
            .sink { [weak self] _ in DispatchQueue.main.async { self?.fitToolbar() } }
            .store(in: &subscriptions)
        state.$widthIndex
            .sink { [weak self] index in self?.lens.zoom = InkState.lensZooms[index] }
            .store(in: &subscriptions)
    }

    /// Resizes the toolbar to its content, keeping its top edge where it is.
    private func fitToolbar() {
        guard let toolbar, let host = toolbar.contentView else { return }
        let size = host.fittingSize
        let top = toolbar.frame.maxY
        var frame = NSRect(x: toolbar.frame.minX, y: top - size.height, width: size.width, height: size.height)
        if let screen = NSScreen.screens.first(where: { $0.frame.intersects(toolbar.frame) })?.visibleFrame {
            frame.origin.x = min(max(frame.minX, screen.minX + 4), screen.maxX - frame.width - 4)
            frame.origin.y = max(frame.minY, screen.minY + 4)
        }
        toolbar.setFrame(frame, display: true)
    }

    // MARK: Showing

    func toggle(on screen: CGRect) {
        if isVisible { hide() } else { show(on: screen) }
    }

    func show(on screen: CGRect) {
        if inkWindow == nil || screen != screenRect { build(on: screen) }
        placeToolbar()
        inkWindow?.orderFrontRegardless()
        toolbar?.orderFrontRegardless()
        isVisible = true
        onVisibilityChange?(true)
    }

    /// Hides the layer. The ink stays for next time; Clear removes it.
    func hide() {
        finishStroke()
        canvas?.endText()
        lens.stop()
        inkWindow?.orderOut(nil)
        toolbar?.orderOut(nil)
        isVisible = false
        onVisibilityChange?(false)
    }

    /// Follows the tablet to another display, keeping the ink.
    func move(to screen: CGRect) {
        guard screen != screenRect else { return }
        let wasVisible = isVisible
        build(on: screen)
        if wasVisible {
            inkWindow?.orderFrontRegardless()
            toolbar?.orderFrontRegardless()
        }
    }

    private func build(on screen: CGRect) {
        inkWindow?.orderOut(nil)
        toolbar?.orderOut(nil)
        screenRect = screen
        let frame = Self.cocoaRect(screen)

        let window = InkWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.level = Self.inkLevel
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        window.isReleasedWhenClosed = false
        let canvas = InkCanvasView(frame: NSRect(origin: .zero, size: frame.size))
        canvas.autoresizingMask = [.width, .height]
        window.contentView = canvas
        self.canvas = canvas
        inkWindow = window
        applyBoard(state.board)
        canvas.show(document.strokes)

        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 640, height: 52),
                            styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = Self.toolbarLevel
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.isMovableByWindowBackground = true
        panel.becomesKeyOnlyIfNeeded = true
        panel.isReleasedWhenClosed = false
        let host = FirstMouseHostingView(rootView: InkToolbar(controller: self, state: state))
        host.frame = panel.contentRect(forFrameRect: panel.frame)
        panel.contentView = host
        let size = host.fittingSize
        panel.setContentSize(size)
        panel.setFrameOrigin(NSPoint(x: frame.midX - size.width / 2, y: frame.maxY - size.height - 10))
        toolbar = panel
    }

    /// Beside the pen button when there is one, otherwise at the top centre of the screen.
    private func placeToolbar() {
        guard let toolbar else { return }
        let size = toolbar.frame.size
        let screenFrame = Self.cocoaRect(screenRect)
        var origin = NSPoint(x: screenFrame.midX - size.width / 2, y: screenFrame.maxY - size.height - 10)
        if let button = anchor() {
            let visible = NSScreen.screens.first(where: { $0.frame.intersects(button) })?.visibleFrame ?? screenFrame
            let x = button.midX > visible.midX ? button.minX - size.width - 10 : button.maxX + 10
            origin = NSPoint(x: min(max(x, visible.minX + 4), visible.maxX - size.width - 4),
                             y: min(max(button.midY - size.height / 2, visible.minY + 4), visible.maxY - size.height - 4))
        }
        toolbar.setFrameOrigin(origin)
    }

    // MARK: Pen input (from the driver)

    /// Strokes that start here go to the ink layer.
    func wantsStroke(at point: CGPoint) -> Bool {
        guard isVisible, state.tool != .spotlight, state.tool != .lens,
              state.tool != .pointer || state.board != .off else { return false }
        if let toolbar, Self.cgRect(toolbar.frame).contains(point) { return false }
        if let button = anchor(), Self.cgRect(button).contains(point) { return false }
        return screenRect.contains(point)
    }

    func handle(_ frame: PenFrame) {
        guard let canvas else { return }
        let point = viewPoint(frame.location)
        let tool = state.tool == .pointer ? InkTool.pen : state.tool // board with pointer selected draws
        if tool == .spotlight || tool == .lens { return }
        if tool == .text {
            if frame.tipDown && !textTap {
                textTap = true
                beginText(at: point)
            } else if !frame.tipDown {
                textTap = false
            }
            return
        }
        if tool == .eraser {
            if frame.tipDown {
                if !erasing {
                    erasing = true
                    document.beginErase()
                }
                let removed = document.erase(x: point.x, y: point.y, radius: InkState.eraserRadius)
                if !removed.isEmpty { canvas.show(document.strokes) }
                canvas.showEraser(at: point, radius: InkState.eraserRadius)
            } else {
                finishStroke()
            }
            return
        }
        if frame.tipDown {
            if live == nil {
                live = InkStroke(id: document.makeID(), tool: tool, paint: state.paint, width: state.width,
                                 shape: tool == .shape ? state.shape : nil)
            }
            if tool == .shape {
                let p = InkPoint(x: point.x, y: point.y, pressure: 1)
                if live?.points.isEmpty == true { live?.points = [p, p] } else { live?.points[1] = p }
                canvas.showLive(live)
            } else if live?.append(InkPoint(x: point.x, y: point.y, pressure: frame.pressure)) == true
                        || live?.points.count == 1 {
                canvas.showLive(live)
            }
        } else {
            finishStroke()
        }
    }

    private func finishStroke() {
        if erasing {
            erasing = false
            document.endErase()
            canvas?.showEraser(at: nil, radius: 0)
            syncState()
        }
        guard let stroke = live else { return }
        live = nil
        canvas?.showLive(nil)
        if stroke.tool == .laser {
            canvas?.fadeLaser(stroke)
        } else if stroke.tool == .shape, let a = stroke.points.first, let b = stroke.points.last,
                  hypot(b.x - a.x, b.y - a.y) < 3 {
            // A tap with the shape tool is not a shape.
            return
        } else {
            document.add(stroke)
            canvas?.show(document.strokes)
            syncState()
        }
    }

    // MARK: Commands (toolbar and express keys)

    func select(_ tool: InkTool) {
        finishStroke()
        canvas?.endText()
        state.tool = tool
        canvas?.showSpotlight(at: tool == .spotlight ? lastPointer.map(viewPoint) : nil)
        if tool == .lens {
            lens.start(on: screenRect, zoom: InkState.lensZooms[state.widthIndex], at: lastPointer) { [weak self] message in
                self?.onMessage?(message)
            }
        } else {
            lens.stop()
        }
    }

    // MARK: Text

    private func beginText(at point: CGPoint) {
        guard let canvas, let window = inkWindow else { return }
        if canvas.isEditingText {
            canvas.endText()
            return
        }
        // The ink window takes the keyboard while typing, then hands it back.
        if !NSRunningApplication.current.isActive { appBeforeText = NSWorkspace.shared.frontmostApplication }
        window.ignoresMouseEvents = false
        NSApp.activate(ignoringOtherApps: true)
        window.makeKey()
        let size = state.width
        let paint = state.paint
        canvas.beginText(at: point, fontSize: size, color: paint.first) { [weak self] text in
            self?.commitText(text, at: point, size: size, paint: paint)
        }
    }

    private func commitText(_ text: String, at point: CGPoint, size: Double, paint: InkPaint) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            document.add(InkStroke(id: document.makeID(), tool: .text, paint: paint, width: size, text: text,
                                   points: [InkPoint(x: point.x, y: point.y, pressure: 1)]))
            canvas?.show(document.strokes)
            syncState()
        }
        inkWindow?.ignoresMouseEvents = state.board == .off
        appBeforeText?.activate()
        appBeforeText = nil
    }

    func select(shape: InkShape) {
        state.shape = shape
        select(.shape)
    }

    /// The pen's position, from every pen report while Draw Anywhere is visible. Drives the spotlight.
    func pointerMoved(to location: CGPoint) {
        lastPointer = location
        guard isVisible else { return }
        if state.tool == .spotlight { canvas?.showSpotlight(at: viewPoint(location)) }
        if state.tool == .lens { lens.move(to: location) }
    }

    @discardableResult
    func nextTool() -> String {
        let order: [InkTool] = [.pen, .highlighter, .shape, .text, .laser, .spotlight, .lens, .eraser, .pointer]
        let next = order[((order.firstIndex(of: state.tool) ?? -1) + 1) % order.count]
        select(next)
        return next.title
    }

    @discardableResult
    func nextColor() -> String {
        let colors = InkColor.palette
        let currentIndex = colors.firstIndex(of: state.paint.first).map { state.paint.isGradient ? -1 : $0 } ?? -1
        let next = colors[(currentIndex + 1) % colors.count]
        setPaint(.solid(next))
        return Self.name(of: next)
    }

    /// Uses a colour or gradient for the current tool (or the pen, if the tool has no colour).
    func setPaint(_ paint: InkPaint) {
        if ![.pen, .highlighter, .shape].contains(state.tool) { select(.pen) }
        state.paint = paint
    }

    static func name(of color: InkColor) -> String {
        let names: [InkColor: String] = [.red: "Red", .blue: "Blue", .green: "Green", .yellow: "Yellow", .black: "Black",
                                         .white: "White", .orange: "Orange", .purple: "Purple", .pink: "Pink",
                                         .teal: "Teal", .brown: "Brown", .gray: "Gray"]
        return names[color] ?? color.hex
    }

    /// Hold-to-erase: erases while on, then returns to the previous tool.
    func setTemporaryEraser(_ on: Bool) {
        if on {
            guard state.tool != .eraser else { return }
            toolBeforeEraser = state.tool
            select(.eraser)
        } else if let previous = toolBeforeEraser {
            toolBeforeEraser = nil
            select(previous)
        }
    }

    func undo() {
        finishStroke()
        if document.undo() { canvas?.show(document.strokes) }
        syncState()
    }

    func redo() {
        finishStroke()
        if document.redo() { canvas?.show(document.strokes) }
        syncState()
    }

    func clear() {
        finishStroke()
        document.clear()
        canvas?.show(document.strokes)
        syncState()
    }

    @discardableResult
    func nextBoard() -> String {
        state.board = state.board.next
        return state.board.boardTitle
    }

    private func applyBoard(_ mode: InkBackground) {
        canvas?.setBoard(mode)
        // On a board the mouse must not click the hidden apps underneath.
        inkWindow?.ignoresMouseEvents = mode == .off
        // Keep ink readable on the new background.
        let pen = state.paints["pen"] ?? .solid(.red)
        if mode == .dark, pen == .solid(.black) {
            state.paints["pen"] = .solid(.white)
        } else if mode != .off && !mode.isDark, pen == .solid(.white) {
            state.paints["pen"] = .solid(.black)
        }
    }

    private func syncState() {
        state.canUndo = document.canUndo
        state.canRedo = document.canRedo
        state.hasInk = !document.isEmpty
    }


    // MARK: Saving

    /// Saves the screen with its ink to Pictures/Nib and copies it to the clipboard.
    func save() {
        guard CGPreflightScreenCaptureAccess() else {
            CGRequestScreenCaptureAccess()
            onMessage?("To save, allow Lax Pen in System Settings › Privacy & Security › Screen Recording, then save again.")
            return
        }
        let pictures: URL
        do {
            pictures = try FileManager.default.url(for: .picturesDirectory, in: .userDomainMask,
                                                   appropriateFor: nil, create: true)
                .appendingPathComponent("Lax Pen", isDirectory: true)
            try FileManager.default.createDirectory(at: pictures, withIntermediateDirectories: true)
        } catch {
            onMessage?("Could not create the Pictures › Lax Pen folder: \(error.localizedDescription)")
            return
        }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        let file = pictures.appendingPathComponent("Lax Pen \(formatter.string(from: Date())).png")
        let rect = screenRect
        toolbar?.orderOut(nil)
        // Give the window server a moment to remove the toolbar before capturing.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            let task = Process()
            task.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            task.arguments = ["-x", "-R", "\(Int(rect.minX)),\(Int(rect.minY)),\(Int(rect.width)),\(Int(rect.height))", file.path]
            task.terminationHandler = { process in
                DispatchQueue.main.async {
                    if self?.isVisible == true { self?.toolbar?.orderFrontRegardless() }
                    guard process.terminationStatus == 0, let image = NSImage(contentsOf: file) else {
                        self?.onMessage?("Saving failed (screencapture exit \(process.terminationStatus)).")
                        return
                    }
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.writeObjects([image])
                    self?.onMessage?("Saved to Pictures › Lax Pen and copied")
                }
            }
            do {
                try task.run()
            } catch {
                self?.toolbar?.orderFrontRegardless()
                self?.onMessage?("Saving failed: \(error.localizedDescription)")
            }
        }
    }

    // MARK: Coordinates

    private var primaryHeight: CGFloat { NSScreen.screens.first?.frame.height ?? 0 }

    /// Global CG rect (top-left origin) to Cocoa screen rect (bottom-left origin).
    static func cocoaRect(_ r: CGRect) -> NSRect {
        let h = NSScreen.screens.first?.frame.height ?? 0
        return NSRect(x: r.minX, y: h - r.maxY, width: r.width, height: r.height)
    }

    static func cgRect(_ r: NSRect) -> CGRect {
        let h = NSScreen.screens.first?.frame.height ?? 0
        return CGRect(x: r.minX, y: h - r.maxY, width: r.width, height: r.height)
    }

    /// Global CG point to canvas coordinates (y up, origin at the bottom-left of the layer).
    private func viewPoint(_ p: CGPoint) -> CGPoint {
        CGPoint(x: p.x - screenRect.minX, y: screenRect.maxY - p.y)
    }
}

/// A borderless window that can take the keyboard while a text box is being typed.
final class InkWindow: NSWindow {
    override var canBecomeKey: Bool { true }
}

/// Lets toolbar buttons respond to the first click without activating Nib first.
final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
