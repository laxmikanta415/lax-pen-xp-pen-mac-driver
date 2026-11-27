import AppKit
import NibDriver
import SwiftUI

/// Live state of a running Tablet Check.
final class TabletCheckModel: ObservableObject {
    @Published private(set) var check = TabletCheck()
    @Published private(set) var pressure = 0.0
    @Published var drawHint: String?
    private var latestPressure = 0.0
    private var timer: Timer?

    func start() {
        check = TabletCheck()
        drawHint = nil
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
            guard let self, self.pressure != self.latestPressure else { return }
            self.pressure = self.latestPressure
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    func feed(_ sample: PenSample) {
        latestPressure = Double(sample.pressure) / Double(DecoV2.maxPressure)
        let before = check.index
        check.feed(sample)
        if check.index != before || check.hint != nil { objectWillChange.send() }
    }

    func feed(keys mask: UInt8) {
        check.feed(keys: mask)
    }

    func skip() { check.skip() }

    /// The drawn line must come from the pen, with pressure that actually varied.
    func lineDrawn(min: Float, max: Float, fromPen: Bool) {
        guard check.current?.kind == .drawLine else { return }
        if !fromPen {
            drawHint = "That line came from the mouse or trackpad. Draw it with the pen."
        } else if max - min < 0.15 {
            drawHint = "The line arrived, but its pressure barely changed. Start light and press harder."
        } else {
            drawHint = nil
            check.complete(.drawLine)
        }
    }
}

struct TabletCheckView: View {
    @EnvironmentObject private var app: AppModel
    @ObservedObject var model: TabletCheckModel
    let done: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Tablet Check").font(.title2.bold())
                    Text("Follow each step. It ticks green by itself. Keys and buttons do nothing else during the check.")
                        .font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                Text("\(model.check.passed.count) of \(TabletCheck.steps.count)")
                    .font(.headline.monospacedDigit()).foregroundStyle(.secondary)
            }

            if app.otherDriverRunning {
                Label("The XP-Pen driver is also running. Quit it (XP-Pen icon in the menu bar › Quit) so it does not fight Lax Pen.",
                      systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .font(.callout)
            }
            if app.status == .waitingForTablet {
                Label("The tablet is not connected. Plug it in to start.", systemImage: "cable.connector")
                    .foregroundStyle(.orange)
            }

            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 6) {
                        ForEach(TabletCheck.steps) { step in
                            row(step).id(step.kind)
                        }
                    }
                    .padding(.vertical, 2)
                }
                .onChange(of: model.check.index) { _ in
                    if let current = model.check.current {
                        withAnimation { proxy.scrollTo(current.kind, anchor: .center) }
                    }
                }
            }

            if model.check.isFinished {
                summary
            } else {
                HStack {
                    Button("Skip This Step") { model.skip() }
                    Button("Start Over") { model.start() }
                    Spacer()
                    Button("Close", action: done)
                }
            }
        }
        .padding(20)
        .frame(width: 560, height: 640)
    }

    @ViewBuilder
    private func row(_ step: CheckStep) -> some View {
        let isCurrent = model.check.current == step
        let passed = model.check.passed.contains(step.kind)
        let skipped = model.check.skipped.contains(step.kind)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: passed ? "checkmark.circle.fill" : skipped ? "minus.circle" : isCurrent ? "circle.dashed" : "circle")
                    .font(.title3)
                    .foregroundStyle(passed ? .green : skipped ? .orange : isCurrent ? Color.accentColor : .secondary)
                Text(step.title).font(isCurrent ? .headline : .body)
                    .foregroundStyle(isCurrent || passed ? .primary : .secondary)
                Spacer()
                if skipped { Text("Skipped").font(.caption).foregroundStyle(.orange) }
            }
            if isCurrent {
                Text(step.instruction).font(.callout)
                if let hint = model.check.hint ?? (step.kind == .drawLine ? model.drawHint : nil) {
                    Text(hint).font(.callout).foregroundStyle(.orange)
                }
                switch step.kind {
                case .lightTouch, .firmPress:
                    pressureBar
                case .drawLine:
                    CanvasRepresentable(clearCount: 0) { minP, maxP, pen in
                        model.lineDrawn(min: minP, max: maxP, fromPen: pen)
                    }
                    .frame(height: 140)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(.quaternary))
                default:
                    EmptyView()
                }
            }
        }
        .padding(12)
        .background(isCurrent ? Color.accentColor.opacity(0.08) : .clear, in: RoundedRectangle(cornerRadius: 10))
    }

    private var pressureBar: some View {
        VStack(alignment: .leading, spacing: 4) {
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(.quaternary)
                    Capsule().fill(Color.accentColor).frame(width: geo.size.width * model.pressure)
                    // Marks for the light limit and the firm level.
                    Rectangle().fill(.secondary).frame(width: 1)
                        .offset(x: geo.size.width * Double(TabletCheck.lightLimit) / Double(DecoV2.maxPressure))
                    Rectangle().fill(.secondary).frame(width: 1)
                        .offset(x: geo.size.width * Double(TabletCheck.firmLevel) / Double(DecoV2.maxPressure))
                }
            }
            .frame(height: 8)
            Text("Pressure \(Int((model.pressure * 100).rounded()))%").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
        }
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 10) {
            if model.check.allPassed {
                Label("Everything works. You're ready to write.", systemImage: "checkmark.seal.fill")
                    .font(.headline).foregroundStyle(.green)
            } else {
                Label("\(model.check.skipped.count) step(s) were skipped. Run the check again to test them.",
                      systemImage: "exclamationmark.circle").font(.headline).foregroundStyle(.orange)
            }
            if let lightest = model.check.lightestTouch {
                Text(String(format: "Your lightest touch registered at %.1f%% of full pressure.",
                            Double(lightest) / Double(DecoV2.maxPressure) * 100))
                    .font(.callout).foregroundStyle(.secondary)
            }
            HStack {
                Button("Check Again") { model.start() }
                Spacer()
                Button("Done", action: done).keyboardShortcut(.defaultAction)
            }
        }
    }
}
