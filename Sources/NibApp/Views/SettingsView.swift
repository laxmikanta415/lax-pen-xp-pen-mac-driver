import NibDriver
import SwiftUI

enum SettingsPane: String, CaseIterable, Identifiable {
    case pen, smoothing, keys, buttons, drawAnywhere, screen, general

    var id: String { rawValue }

    var title: String {
        switch self {
        case .pen: return "Pen"
        case .smoothing: return "Smoothing"
        case .screen: return "Screen"
        case .buttons: return "Pen Buttons"
        case .keys: return "Express Keys"
        case .drawAnywhere: return "Draw Anywhere"
        case .general: return "General"
        }
    }

    var symbol: String {
        switch self {
        case .pen: return "pencil"
        case .smoothing: return "scribble.variable"
        case .screen: return "display"
        case .buttons: return "button.programmable"
        case .keys: return "keyboard"
        case .drawAnywhere: return "scribble"
        case .general: return "gearshape"
        }
    }
}

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @State private var selection: SettingsPane?

    init(initial: SettingsPane = .pen) {
        _selection = State(initialValue: initial)
    }

    var body: some View {
        NavigationSplitView {
            List(SettingsPane.allCases, selection: $selection) { pane in
                Label(pane.title, systemImage: pane.symbol).tag(pane)
            }
            .navigationSplitViewColumnWidth(min: 170, ideal: 180, max: 220)
            .safeAreaInset(edge: .bottom) { StatusBadge().padding(12) }
        } detail: {
            switch selection ?? .pen {
            case .pen: PenPane()
            case .smoothing: SmoothingPane()
            case .screen: ScreenPane()
            case .buttons: ButtonsPane()
            case .keys: KeysPane()
            case .drawAnywhere: DrawAnywherePane()
            case .general: GeneralPane()
            }
        }
    }
}

/// Tablet and permission state, bottom of the sidebar.
struct StatusBadge: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        HStack(spacing: 8) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(text).font(.callout).foregroundStyle(.secondary)
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }

    private var color: Color {
        guard model.hasPermission else { return .orange }
        switch model.status {
        case .active: return .green
        case .paused: return .yellow
        case .waitingForTablet: return .secondary
        }
    }

    private var text: String {
        guard model.hasPermission else { return "Needs permission" }
        switch model.status {
        case .active: return "Tablet connected"
        case .paused: return "Paused"
        case .waitingForTablet: return "Tablet not connected"
        }
    }
}

/// Binding helper so panes can bind straight to one settings field.
extension AppModel {
    func binding<T>(_ keyPath: WritableKeyPath<DriverSettings, T>) -> Binding<T> {
        Binding(get: { self.settings[keyPath: keyPath] }, set: { self.settings[keyPath: keyPath] = $0 })
    }
}
