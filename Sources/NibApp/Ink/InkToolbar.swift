import AppKit
import NibInk
import SwiftUI

/// What a tools bar can ask its owner to do.
struct InkActions {
    var select: (InkTool) -> Void
    var selectShape: (InkShape) -> Void
    var setPaint: (InkPaint) -> Void
    var undo: () -> Void
    var redo: () -> Void
    var clear: () -> Void
}

/// The Draw Anywhere toolbar.
struct InkToolbar: View {
    let controller: InkOverlayController
    @ObservedObject var state: InkState

    var body: some View {
        InkToolsBar(tools: InkToolsBar<EmptyView>.overlayTools, actions: InkActions(
            select: { controller.select($0) },
            selectShape: { controller.select(shape: $0) },
            setPaint: { controller.setPaint($0) },
            undo: { controller.undo() }, redo: { controller.redo() }, clear: { controller.clear() }
        ), state: state) {
            // One tap per board, no drop-down: a menu would stay open when the pen taps outside it.
            InkToolsBar<EmptyView>.iconButton(state.board == .off ? "rectangle.dashed" : "rectangle.fill",
                                              "Board: \(state.board.boardTitle). Tap for the next one.", enabled: true) {
                controller.onMessage?(controller.nextBoard())
            }
            InkToolsBar<EmptyView>.iconButton("square.and.arrow.down", "Save screenshot with ink", enabled: true) { controller.save() }
            // The round pen button closes Draw Anywhere; a second close button only appears without it.
            if !state.penButtonShown {
                InkToolsBar<EmptyView>.iconButton("xmark.circle.fill", "Close Draw Anywhere", enabled: true) { controller.hide() }
            }
        }
    }
}

/// Tools, colours, widths and undo, plus whatever the owner adds at the end.
struct InkToolsBar<Trailing: View>: View {
    let tools: [InkTool]
    let actions: InkActions
    @ObservedObject var state: InkState
    @ViewBuilder let trailing: () -> Trailing
    @State private var customColor = Color.red
    @State private var gradientStart = Color.orange
    @State private var gradientEnd = Color.purple

    /// Tap target for tool and action buttons, sized for a pen.
    static var buttonSize: CGSize { CGSize(width: 34, height: 32) }

    static var overlayTools: [InkTool] {
        [.pointer, .pen, .highlighter, .shape, .text, .laser, .spotlight, .lens, .eraser]
    }
    static var notebookTools: [InkTool] { [.pen, .highlighter, .shape, .text, .eraser] }

    static func symbol(_ tool: InkTool) -> String {
        switch tool {
        case .pointer: return "cursorarrow"
        case .pen: return "pencil"
        case .highlighter: return "highlighter"
        case .shape: return "arrow.up.right"
        case .text: return "textformat"
        case .laser: return "wand.and.rays"
        case .spotlight: return "flashlight.on.fill"
        case .lens: return "plus.magnifyingglass"
        case .eraser: return "eraser"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            mainRow
            if state.showPaints {
                Divider()
                paintsRow
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24))
        .overlay(RoundedRectangle(cornerRadius: 24).stroke(.white.opacity(0.15)))
    }

    // MARK: Main row

    private var mainRow: some View {
        HStack(spacing: 10) {
            HStack(spacing: 2) {
                ForEach(tools, id: \.self) { tool in
                    if tool == .shape {
                        ForEach(InkShape.allCases, id: \.self) { shapeButton($0) }
                    } else {
                        toolButton(tool, Self.symbol(tool))
                    }
                }
            }
            divider
            HStack(spacing: 6) {
                ForEach(InkColor.palette, id: \.self) { color in
                    swatch(.solid(color), help: InkOverlayController.name(of: color))
                }
                Button { state.showPaints.toggle() } label: {
                    Circle()
                        .fill(AngularGradient(colors: [.red, .yellow, .green, .cyan, .blue, .purple, .red], center: .center))
                        .frame(width: 21, height: 21)
                        .overlay(Image(systemName: state.showPaints ? "chevron.up" : "plus")
                            .font(.system(size: 9, weight: .heavy)).foregroundStyle(.white))
                        .padding(2)
                }
                .buttonStyle(.plain)
                .help("More colours and gradients")
            }
            divider
            HStack(spacing: 4) {
                ForEach(0..<3, id: \.self) { widthDot($0) }
            }
            .help(state.tool == .lens ? "Zoom: 1.5×, 2×, 3×" : state.tool == .text ? "Text size" : "Thickness")
            divider
            HStack(spacing: 2) {
                Self.iconButton("arrow.uturn.backward", "Undo", enabled: state.canUndo, action: actions.undo)
                Self.iconButton("arrow.uturn.forward", "Redo", enabled: state.canRedo, action: actions.redo)
                Self.iconButton("trash", "Clear", enabled: state.hasInk, action: actions.clear)
            }
            divider
            trailing()
        }
    }

    // MARK: Colours and gradients

    private var paintsRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                label("Colours")
                ForEach(InkColor.extended, id: \.self) { color in
                    swatch(.solid(color), help: InkOverlayController.name(of: color))
                }
                if !state.recentColors.isEmpty {
                    divider
                    ForEach(state.recentColors, id: \.self) { color in
                        swatch(.solid(color), help: color.hex)
                    }
                }
            }
            HStack(spacing: 6) {
                label("Gradients")
                ForEach(InkPaint.gradients, id: \.name) { swatch($0.paint, help: $0.name) }
                divider
                Text("Any colour").font(.caption)
                ColorPicker("Any colour", selection: Binding(get: { customColor }, set: { color in
                    customColor = color
                    if let ink = Self.inkColor(color) {
                        actions.setPaint(.solid(ink))
                        state.addRecent(ink)
                    }
                }), supportsOpacity: false)
                .labelsHidden()
                divider
                Text("Your gradient").font(.caption)
                ColorPicker("From", selection: $gradientStart, supportsOpacity: false).labelsHidden()
                ColorPicker("To", selection: $gradientEnd, supportsOpacity: false).labelsHidden()
                Button("Use") {
                    if let a = Self.inkColor(gradientStart), let b = Self.inkColor(gradientEnd) {
                        actions.setPaint(InkPaint([a, b]))
                    }
                }
                .controlSize(.small)
            }
        }
    }

    private func label(_ text: String) -> some View {
        Text(text).font(.caption).foregroundStyle(.secondary).frame(width: 62, alignment: .leading)
    }

    private func swatch(_ paint: InkPaint, help: String) -> some View {
        let selected = state.paint == paint
        return Button { actions.setPaint(paint) } label: {
            Circle()
                .fill(Self.fill(paint))
                .frame(width: 21, height: 21)
                .overlay(Circle().stroke(Color.primary.opacity(selected ? 0.9 : 0.2), lineWidth: selected ? 2.5 : 1))
                .padding(3)
        }
        .buttonStyle(.plain)
        .help(help)
    }

    static func fill(_ paint: InkPaint) -> AnyShapeStyle {
        let colors = paint.colors.map { Color(red: $0.red, green: $0.green, blue: $0.blue) }
        if paint.isGradient {
            return AnyShapeStyle(LinearGradient(colors: colors, startPoint: .bottomLeading, endPoint: .topTrailing))
        }
        return AnyShapeStyle(colors[0])
    }

    static func inkColor(_ color: Color) -> InkColor? {
        guard let rgb = NSColor(color).usingColorSpace(.sRGB) else { return nil }
        return InkColor(red: Double(rgb.redComponent), green: Double(rgb.greenComponent), blue: Double(rgb.blueComponent))
    }

    // MARK: Pieces

    private var divider: some View {
        Rectangle().fill(.secondary.opacity(0.3)).frame(width: 1, height: 22)
    }

    private func shapeButton(_ shape: InkShape) -> some View {
        let selected = state.tool == .shape && state.shape == shape
        return Button { actions.selectShape(shape) } label: {
            Image(systemName: Self.symbol(shape))
                .font(.system(size: 15, weight: .medium))
                .frame(width: Self.buttonSize.width, height: Self.buttonSize.height)
                .background(selected ? Color.accentColor.opacity(0.25) : .clear, in: RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .help(shape.title)
    }

    static func symbol(_ shape: InkShape) -> String {
        switch shape {
        case .line: return "line.diagonal"
        case .arrow: return "arrow.up.right"
        case .rectangle: return "rectangle"
        case .ellipse: return "circle"
        }
    }

    private func toolButton(_ tool: InkTool, _ symbol: String) -> some View {
        Button { actions.select(tool) } label: {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .medium))
                .frame(width: Self.buttonSize.width, height: Self.buttonSize.height)
                .background(state.tool == tool ? Color.accentColor.opacity(0.25) : .clear,
                            in: RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .help(tool.title)
    }

    private func widthDot(_ index: Int) -> some View {
        let size = [6.0, 10, 15][index]
        return Button { state.widthIndex = index } label: {
            Circle()
                .fill(Color.primary.opacity(state.widthIndex == index ? 0.9 : 0.35))
                .frame(width: size, height: size)
                .frame(width: 26, height: 32)
        }
        .buttonStyle(.plain)
        .help(["Thin", "Medium", "Thick"][index])
    }

    static func iconButton(_ symbol: String, _ help: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .medium))
                .frame(width: buttonSize.width, height: buttonSize.height)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.35)
        .help(help)
    }
}
