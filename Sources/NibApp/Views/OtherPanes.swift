import AppKit
import NibDriver
import SwiftUI
import UniformTypeIdentifiers

struct SmoothingPane: View {
    @EnvironmentObject private var model: AppModel
    @State private var showAdvanced = false

    var body: some View {
        Form {
            Section {
                LabeledContent("Line smoothing") {
                    VStack(alignment: .leading, spacing: 4) {
                        Slider(value: model.binding(\.smoothing), in: 0...1) {
                            EmptyView()
                        } minimumValueLabel: {
                            Text("Off").font(.caption)
                        } maximumValueLabel: {
                            Text("Strong").font(.caption)
                        }
                        Text(smoothingDescription).font(.caption).foregroundStyle(.secondary)
                    }
                }
                Toggle("Smooth pressure", isOn: model.binding(\.pressureSmoothing))
                DisclosureGroup("Advanced", isExpanded: $showAdvanced) {
                    LabeledContent("Step aside when moving") {
                        Slider(value: model.binding(\.smoothingSpeedResponse), in: 0.001...0.02) {
                            EmptyView()
                        } minimumValueLabel: {
                            Text("Slow").font(.caption)
                        } maximumValueLabel: {
                            Text("Fast").font(.caption)
                        }
                    }
                }
            } header: {
                Text("Smoothing")
            } footer: {
                Text("Smoothing removes wobble when you write slowly and steps aside when you move fast, so the line keeps up with the pen. Smooth pressure keeps line thickness even when your hand pressure wavers.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section {
                TestCanvas().frame(height: 240)
            } header: {
                Text("Try it")
            }
        }
        .formStyle(.grouped)
    }

    private var smoothingDescription: String {
        let s = model.settings.smoothing
        if s == 0 { return "Off: the raw pen position." }
        if s < 0.35 { return "Light" }
        if s < 0.7 { return "Medium" }
        return "Strong"
    }
}

struct ScreenPane: View {
    @EnvironmentObject private var model: AppModel
    @State private var displays = Displays.all()

    var body: some View {
        Form {
            Section {
                Picker("Tablet controls", selection: model.binding(\.displayIndex)) {
                    ForEach(Array(displays.enumerated()), id: \.offset) { index, display in
                        Text(index == 0 ? "\(display.name) (main)" : display.name).tag(index)
                    }
                }
                Toggle("Keep proportions", isOn: model.binding(\.keepAspectRatio))
                Toggle("Left-handed (keys on the right)", isOn: model.binding(\.leftHanded))
            } header: {
                Text("Screen")
            } footer: {
                Text("Keep proportions trims the tablet's drawing area to the screen's shape, so circles stay round.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section {
                TabletAreaDiagram(settings: model.settings, displays: displays)
                    .frame(height: 170)
            } header: {
                Text("Active area of the tablet")
            }
        }
        .formStyle(.grouped)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in
            displays = Displays.all()
        }
    }
}

/// The tablet with its key strip beside the drawing area, and the part that maps to the screen highlighted.
struct TabletAreaDiagram: View {
    let settings: DriverSettings
    let displays: [DisplayInfo]

    /// The key strip is about a fifth of the drawing area's width on the Deco 01 V2.
    static let keyStripRatio: CGFloat = 0.2

    var body: some View {
        Canvas { context, size in
            // All CGFloat: mixing in Double is ambiguous for older Swift compilers.
            let tabletWidth = CGFloat(DecoV2.maxX), tabletHeight = CGFloat(DecoV2.maxY)
            let drawingAspect: CGFloat = tabletWidth / tabletHeight
            let bodyAspect: CGFloat = drawingAspect * (1 + Self.keyStripRatio)
            var height: CGFloat = size.height - 4
            var width: CGFloat = height * bodyAspect
            if width > size.width - 4 {
                width = size.width - 4
                height = width / bodyAspect
            }
            let body = CGRect(x: (size.width - width) / 2, y: (size.height - height) / 2, width: width, height: height)
            context.fill(Path(roundedRect: body, cornerRadius: 10), with: .color(.secondary.opacity(0.15)))
            context.stroke(Path(roundedRect: body, cornerRadius: 10), with: .color(.secondary.opacity(0.5)))

            let stripWidth: CGFloat = width * Self.keyStripRatio / (1 + Self.keyStripRatio)
            let drawingX = settings.leftHanded ? body.minX : body.minX + stripWidth
            let drawing = CGRect(x: drawingX, y: body.minY, width: width - stripWidth, height: height).insetBy(dx: 6, dy: 6)
            context.stroke(Path(roundedRect: drawing, cornerRadius: 4), with: .color(.secondary.opacity(0.45)),
                           style: StrokeStyle(lineWidth: 1, dash: [4, 3]))

            let screen = displays.indices.contains(settings.displayIndex)
                ? displays[settings.displayIndex].bounds : CGRect(x: 0, y: 0, width: 16, height: 10)
            var area = AreaMapper(screen: screen, keepAspectRatio: settings.keepAspectRatio).tabletArea
            if settings.leftHanded {
                // Rotated 180 degrees: the trimmed margins swap sides.
                area.origin = CGPoint(x: tabletWidth - area.maxX, y: tabletHeight - area.maxY)
            }
            let scale: CGFloat = drawing.width / tabletWidth
            let active = CGRect(x: drawing.minX + area.minX * scale, y: drawing.minY + area.minY * scale,
                                width: area.width * scale, height: area.height * scale)
            context.fill(Path(roundedRect: active, cornerRadius: 4), with: .color(.accentColor.opacity(0.35)))

            // Express keys in two groups of four on the strip.
            let stripX = settings.leftHanded ? body.maxX - stripWidth / 2 : body.minX + stripWidth / 2
            let diameter: CGFloat = min(stripWidth * 0.32, height * 0.07)
            for i in 0..<DecoV2.expressKeyCount {
                let step: CGFloat = 0.14 + CGFloat(i) * 0.09 + (i >= 4 ? 0.06 : 0)
                let y: CGFloat = body.minY + height * step
                context.fill(Path(ellipseIn: CGRect(x: stripX - diameter / 2, y: y - diameter / 2,
                                                    width: diameter, height: diameter)),
                             with: .color(.secondary.opacity(0.8)))
            }
        }
        .accessibilityLabel("Tablet with the active area highlighted")
    }
}

struct ButtonsPane: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        Form {
            Section {
                LabeledContent("Lower side button", value: "Right click")
                LabeledContent("Upper side button", value: "Middle click")
            } header: {
                Text("Side switch")
            }
            Section {
                Toggle("Click as soon as a side button is pressed", isOn: model.binding(\.sideButtonsClickOnPress))
                Toggle("Ignore side buttons while drawing", isOn: model.binding(\.ignoreSideButtonsWhileDrawing))
            } footer: {
                Text("Clicking on press keeps menus open however long you hold the button. Turn it off to hold the button for right-button dragging. Ignoring side buttons while drawing stops accidental presses from your grip during firm strokes.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

struct GeneralPane: View {
    @EnvironmentObject private var model: AppModel
    @State private var confirmReset = false

    var body: some View {
        Form {
            Section {
                Toggle("Open Lax Pen at login", isOn: Binding(get: { model.launchAtLogin },
                                                          set: { model.setLaunchAtLogin($0) }))
                if model.launchAtLoginNeedsApproval {
                    Text("Approve Lax Pen in System Settings › General › Login Items.")
                        .font(.caption).foregroundStyle(.orange)
                }
            }
            Section {
                LabeledContent("Accessibility") {
                    if model.hasPermission {
                        Label("Allowed", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    } else {
                        Button("Open System Settings") { model.openAccessibilitySettings() }
                    }
                }
                LabeledContent("Tablet") {
                    Text(model.status == .waitingForTablet ? "Not connected" : "XP-Pen Deco 01 V2")
                }
                if model.otherDriverRunning {
                    Label("XP-Pen's own driver is running. Quit it so it does not fight Lax Pen.",
                          systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                }
                Button("Run the Tablet Check…") { model.onOpenCheck?() }
            } header: {
                Text("Status")
            }
            Section {
                HStack {
                    Button("Export Settings…", action: export)
                    Button("Import Settings…", action: importFile)
                    Spacer()
                    Button("Reset to Defaults") { confirmReset = true }
                }
            } header: {
                Text("Settings")
            } footer: {
                Text("Export your settings to copy them to another Mac.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section {
                LabeledContent("Version", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "development")
            }
        }
        .formStyle(.grouped)
        .confirmationDialog("Reset all settings to their defaults?", isPresented: $confirmReset) {
            Button("Reset", role: .destructive) { model.resetSettings() }
        }
    }

    private func export() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Lax Pen Settings.json"
        panel.allowedContentTypes = [.json]
        if panel.runModal() == .OK, let url = panel.url { model.exportSettings(to: url) }
    }

    private func importFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url { model.importSettings(from: url) }
    }
}

struct DrawAnywherePane: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        Form {
            Section {
                LabeledContent("Turn on or off") {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("The floating pen button, express key 4, or ⌃⌥D")
                        Text("or the Lax Pen menu in the menu bar").font(.caption).foregroundStyle(.secondary)
                    }
                }
                Toggle("Show the floating pen button", isOn: model.binding(\.showPenButton))
                Button(model.inkVisible ? "Turn Draw Anywhere Off" : "Turn Draw Anywhere On") {
                    model.toggleDrawAnywhere()
                }
            } header: {
                Text("Draw Anywhere")
            } footer: {
                Text("Write and draw on top of anything on screen: slides, websites, documents, video calls. The mouse and trackpad keep working underneath. Choose Pointer in the toolbar to use the pen on apps while your ink stays visible.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section {
                row("pencil", "Pen", "Pressure-sensitive ink")
                row("highlighter", "Highlighter", "See-through, constant width")
                row("arrow.up.right", "Shapes", "Line, arrow, rectangle and ellipse")
                row("textformat", "Text", "Tap, type, then press Esc or tap elsewhere. The width dots set the size.")
                row("wand.and.rays", "Laser", "Glows, then fades away by itself")
                row("flashlight.on.fill", "Spotlight", "Dims everything except a circle around the pen")
                row("plus.magnifyingglass", "Zoom lens", "Magnifies around the pen. The width dots set 1.5×, 2× or 3×. Needs Screen Recording permission.")
                row("eraser", "Eraser", "Removes whole strokes. Hold express key 6 to erase for a moment.")
                row("rectangle.fill", "Board", "Blank, dark, grid, ruled or dotted page over the screen")
                row("square.and.arrow.down", "Save", "Screenshot with your ink to Pictures › Lax Pen, also copied")
            } header: {
                Text("Tools")
            }
            Section {
                ForEach(0..<DecoV2.expressKeyCount, id: \.self) { index in
                    LabeledContent("Key \(index + 1)",
                                   value: model.settings.keyProfile(id: KeyProfile.drawAnywhereID)?.keys[index].title ?? "")
                }
            } header: {
                Text("Express keys while Draw Anywhere is on")
            } footer: {
                Text("Change these in Express Keys › Profile › While Draw Anywhere is on.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private func row(_ symbol: String, _ title: String, _ detail: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).frame(width: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}
