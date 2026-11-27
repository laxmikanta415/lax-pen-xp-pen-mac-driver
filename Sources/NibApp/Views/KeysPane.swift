import AppKit
import NibDriver
import SwiftUI
import UniformTypeIdentifiers

struct KeysPane: View {
    @EnvironmentObject private var model: AppModel
    @State private var profileID = KeyProfile.defaultID
    @State private var confirmReset = false

    var body: some View {
        Form {
            Section {
                Picker("Profile", selection: $profileID) {
                    ForEach(model.settings.keyProfiles) { profile in
                        Text(profile.name).tag(profile.id)
                    }
                }
                profileDetail
            } header: {
                Text("Express keys")
            } footer: {
                Text("Each app can have its own key layout. While Draw Anywhere is on, its own layout is used.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section {
                HStack(alignment: .top, spacing: 24) {
                    TabletKeysDiagram(liveKeys: model.liveKeys, leftHanded: model.settings.leftHanded)
                        .frame(width: 70, height: 300)
                    VStack(spacing: 8) {
                        ForEach(0..<DecoV2.expressKeyCount, id: \.self) { index in
                            if index == 4 { Divider() }
                            KeyRow(index: index, action: keyBinding(index), isPressed: model.liveKeys & (1 << index) != 0)
                        }
                    }
                }
                .padding(.vertical, 4)
            } footer: {
                Text("Press a key on the tablet to see its row light up.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section {
                Toggle("Keys 1 and 2 together pause or resume the pen", isOn: model.binding(\.pauseChord))
                Toggle("Show the action's name on screen", isOn: model.binding(\.showKeyHints))
                LabeledContent("Precision speed") {
                    HStack {
                        Slider(value: model.binding(\.precisionScale), in: 0.1...0.6)
                        Text("\(Int(model.settings.precisionScale * 100))%").monospacedDigit().frame(width: 40)
                    }
                }
                Button("Reset All Keys to Defaults…") { confirmReset = true }
            } header: {
                Text("Options")
            }
        }
        .formStyle(.grouped)
        .confirmationDialog("Reset every key profile to the defaults?", isPresented: $confirmReset) {
            Button("Reset Keys", role: .destructive) {
                model.settings.keyProfiles = KeyProfile.defaults
                profileID = KeyProfile.defaultID
            }
        }
        .onAppear {
            if !model.settings.keyProfiles.contains(where: { $0.id == profileID }) { profileID = KeyProfile.defaultID }
        }
    }

    private var profileIndex: Int? {
        model.settings.keyProfiles.firstIndex { $0.id == profileID }
    }

    private func keyBinding(_ key: Int) -> Binding<KeyAction> {
        Binding(
            get: { profileIndex.map { model.settings.keyProfiles[$0].keys[key] } ?? .none },
            set: { value in if let i = profileIndex { model.settings.keyProfiles[i].keys[key] = value } }
        )
    }

    @ViewBuilder
    private var profileDetail: some View {
        if let index = profileIndex {
            let profile = model.settings.keyProfiles[index]
            if profile.isDefault {
                Text("Used in every app that has no profile of its own.").font(.caption).foregroundStyle(.secondary)
            } else if profile.isDrawAnywhere {
                Text("Used while Draw Anywhere is on.").font(.caption).foregroundStyle(.secondary)
            } else {
                LabeledContent("Apps") {
                    VStack(alignment: .trailing, spacing: 4) {
                        ForEach(profile.appBundleIDs, id: \.self) { bundleID in
                            HStack {
                                Text(Self.appName(bundleID))
                                Button {
                                    model.settings.keyProfiles[index].appBundleIDs.removeAll { $0 == bundleID }
                                } label: { Image(systemName: "minus.circle") }
                                    .buttonStyle(.borderless)
                            }
                        }
                        Button("Add App…") { addApp(to: index) }
                    }
                }
                Button("Delete This Profile", role: .destructive) {
                    model.settings.keyProfiles.remove(at: index)
                    profileID = KeyProfile.defaultID
                }
            }
        }
        Button("New Profile for an App…", action: newProfile)
    }

    private func chooseApp() -> (name: String, bundleID: String)? {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url, let bundle = Bundle(url: url),
              let id = bundle.bundleIdentifier else { return nil }
        return (FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: ""), id)
    }

    private func addApp(to index: Int) {
        guard let app = chooseApp() else { return }
        // An app belongs to one profile only.
        for i in model.settings.keyProfiles.indices { model.settings.keyProfiles[i].appBundleIDs.removeAll { $0 == app.bundleID } }
        model.settings.keyProfiles[index].appBundleIDs.append(app.bundleID)
    }

    private func newProfile() {
        guard let app = chooseApp() else { return }
        for i in model.settings.keyProfiles.indices { model.settings.keyProfiles[i].appBundleIDs.removeAll { $0 == app.bundleID } }
        let base = model.settings.keyProfile(forApp: nil).keys
        let profile = KeyProfile(name: app.name, appBundleIDs: [app.bundleID], keys: base)
        model.settings.keyProfiles.append(profile)
        profileID = profile.id
    }

    static func appName(_ bundleID: String) -> String {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return bundleID }
        return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
    }
}

/// One express key: its number, what it does, and the editor for that action.
private struct KeyRow: View {
    let index: Int
    @Binding var action: KeyAction
    let isPressed: Bool

    var body: some View {
        HStack(spacing: 10) {
            Text("\(index + 1)")
                .font(.system(size: 12, weight: .bold, design: .rounded))
                .frame(width: 22, height: 22)
                .background(Circle().fill(isPressed ? Color.accentColor : Color.secondary.opacity(0.2)))
                .foregroundStyle(isPressed ? Color.white : Color.primary)
            ActionMenu(action: $action).frame(width: 190, alignment: .leading)
            editor
            Spacer(minLength: 0)
        }
        .animation(.easeOut(duration: 0.1), value: isPressed)
    }

    @ViewBuilder
    private var editor: some View {
        switch action {
        case let .shortcut(combo, repeats):
            ShortcutRecorder(combo: Binding(get: { combo }, set: { action = .shortcut(combo: $0, repeats: repeats) }),
                             allowModifiersOnly: false)
            Toggle("Repeat", isOn: Binding(get: { repeats }, set: { action = .shortcut(combo: combo, repeats: $0) }))
                .toggleStyle(.checkbox)
                .help("Keep repeating while the key is held")
        case let .hold(combo):
            ShortcutRecorder(combo: Binding(get: { combo }, set: { action = .hold(combo: $0) }), allowModifiersOnly: true)
        default:
            EmptyView()
        }
    }
}

/// Menu of every action a key can do.
private struct ActionMenu: View {
    @Binding var action: KeyAction

    private static let groups: [(String, [KeyAction])] = [
        ("Keyboard", [.shortcut(combo: KeyCombo(), repeats: false), .hold(combo: KeyCombo())]),
        ("Mouse", [.click(button: .left), .click(button: .right), .click(button: .middle)]),
        ("Pen", [.scroll(up: true), .scroll(up: false), .pan, .precision]),
        ("Draw Anywhere", [.toggleInk, .inkUndo, .inkRedo, .inkNextTool, .inkNextColor, .inkEraser, .inkClear, .inkBoard]),
        ("Lax Pen", [.openNotebook, .nextDisplay, .togglePause, .showKeyMap, .openSettings]),
    ]

    var body: some View {
        Menu(label) {
            Button("Nothing") { action = .none }
            ForEach(Self.groups, id: \.0) { group in
                Section(group.0) {
                    ForEach(group.1, id: \.self) { candidate in
                        Button(Self.menuTitle(candidate)) { action = candidate }
                    }
                }
            }
        }
        .fixedSize()
    }

    private var label: String {
        switch action {
        case let .shortcut(combo, _): return combo.isEmpty ? "Keyboard shortcut" : (combo.name ?? "Keyboard shortcut")
        case let .hold(combo): return combo.isEmpty ? "Hold keys" : (combo.name ?? "Hold keys")
        default: return action.title
        }
    }

    private static func menuTitle(_ action: KeyAction) -> String {
        switch action {
        case .shortcut: return "Keyboard Shortcut…"
        case .hold: return "Hold Keys While Pressed…"
        case .scroll(up: true): return "Scroll Up (hold to keep scrolling)"
        case .scroll(up: false): return "Scroll Down (hold to keep scrolling)"
        case .pan: return "Pan (hold, then drag with pen)"
        case .precision: return "Precision (hold for fine control)"
        default: return action.title
        }
    }
}

/// Click, then type a shortcut. Esc cancels. For held keys, modifiers alone (like ⌥) also work.
struct ShortcutRecorder: View {
    @Binding var combo: KeyCombo
    let allowModifiersOnly: Bool
    @State private var recording = false
    @State private var monitor: Any?
    @State private var peakModifiers: KeyModifiers = []

    var body: some View {
        Button(recording ? "Type the shortcut…" : (combo.isEmpty ? "Record Shortcut" : combo.display)) {
            recording ? stop() : start()
        }
        .help(combo.name.map { "\($0): \(combo.display)" } ?? "Click, then press the keys")
        .onDisappear(perform: stop)
    }

    private func start() {
        recording = true
        peakModifiers = []
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { event in
            handle(event)
            return nil
        }
    }

    private func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        recording = false
    }

    private func handle(_ event: NSEvent) {
        let modifiers = Self.modifiers(event.modifierFlags)
        if event.type == .flagsChanged {
            peakModifiers.formUnion(modifiers)
            if modifiers.isEmpty && !peakModifiers.isEmpty && allowModifiersOnly {
                combo = KeyCombo(modifiers: peakModifiers)
                stop()
            }
            return
        }
        if event.keyCode == SpecialKeys.escape && modifiers.isEmpty {
            stop()
            return
        }
        var character: String?
        if SpecialKeys.name(event.keyCode) == nil,
           let typed = event.characters(byApplyingModifiers: []), !typed.isEmpty,
           typed.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) }) {
            character = typed.lowercased()
        }
        combo = KeyCombo(keyCode: event.keyCode, character: character, modifiers: modifiers)
        stop()
    }

    static func modifiers(_ flags: NSEvent.ModifierFlags) -> KeyModifiers {
        var m = KeyModifiers()
        if flags.contains(.control) { m.insert(.control) }
        if flags.contains(.option) { m.insert(.option) }
        if flags.contains(.shift) { m.insert(.shift) }
        if flags.contains(.command) { m.insert(.command) }
        return m
    }
}

/// The tablet's left edge with its 8 keys, lit while pressed.
private struct TabletKeysDiagram: View {
    let liveKeys: UInt8
    let leftHanded: Bool

    var body: some View {
        GeometryReader { geo in
            ZStack {
                RoundedRectangle(cornerRadius: 10).fill(.quaternary.opacity(0.6))
                VStack(spacing: 0) {
                    ForEach(0..<DecoV2.expressKeyCount, id: \.self) { index in
                        if index == 4 { Spacer().frame(height: geo.size.height * 0.08) }
                        Circle()
                            .fill(liveKeys & (1 << index) != 0 ? Color.accentColor : Color.primary.opacity(0.55))
                            .frame(width: 18, height: 18)
                            .frame(maxHeight: .infinity)
                    }
                }
                .padding(.vertical, 14)
            }
        }
        .accessibilityLabel("Tablet keys")
    }
}
