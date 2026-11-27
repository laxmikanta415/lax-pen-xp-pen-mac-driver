import SwiftUI

struct OnboardingView: View {
    @EnvironmentObject private var model: AppModel
    let done: () -> Void
    let tune: () -> Void
    let check: () -> Void

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "pencil.line")
                .font(.system(size: 44, weight: .light))
                .foregroundStyle(Color.accentColor)
            Text("Welcome to Lax Pen").font(.title2.bold())
            Text("Lax Pen makes your XP-Pen tablet light and smooth to write with, in every app.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 12) {
                row(done: model.status != .waitingForTablet,
                    title: "Tablet",
                    detail: model.status != .waitingForTablet ? "Deco 01 V2 found" : "Plug in the tablet")
                row(done: model.hasPermission,
                    title: "Accessibility permission",
                    detail: model.hasPermission
                        ? "Allowed"
                        : "Lets Lax Pen move the pointer and send pen strokes to apps")
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))

            if model.otherDriverRunning {
                Label("XP-Pen's own driver is running. Quit it from its menu bar icon so the two do not fight.",
                      systemImage: "exclamationmark.triangle.fill")
                    .font(.callout).foregroundStyle(.orange)
            }
            if model.hasPermission {
                VStack(spacing: 8) {
                    Button("Run the Tablet Check", action: check)
                        .keyboardShortcut(.defaultAction)
                        .controlSize(.large)
                    Text("A one-minute, step-by-step test of the pen, buttons and keys.")
                        .font(.caption).foregroundStyle(.secondary)
                    HStack {
                        Button("Tune the Pen…", action: tune)
                        Button("Skip", action: done)
                    }
                }
            } else {
                VStack(spacing: 8) {
                    Button("Allow Access…") { model.requestPermission() }
                        .keyboardShortcut(.defaultAction)
                        .controlSize(.large)
                    Text("In System Settings, turn on Lax Pen under Privacy & Security › Accessibility. This window updates by itself.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
            }
        }
        .padding(28)
        .frame(width: 500)
    }

    private func row(done: Bool, title: String, detail: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: done ? "checkmark.circle.fill" : "circle.dashed")
                .font(.title3)
                .foregroundStyle(done ? .green : .secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}
