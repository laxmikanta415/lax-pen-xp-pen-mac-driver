import NibDriver
import SwiftUI

struct PenPane: View {
    @EnvironmentObject private var model: AppModel

    /// Presets for the pressure curve exponent.
    private static let presets: [(name: String, curve: Double)] = [
        ("Very soft", 0.45), ("Soft", 0.6), ("Linear", 1.0), ("Firm", 1.5),
    ]

    var body: some View {
        Form {
            Section {
                LabeledContent("Tip sensitivity") {
                    VStack(alignment: .leading, spacing: 4) {
                        Slider(value: tipPercent, in: 0.1...5) {
                            EmptyView()
                        } minimumValueLabel: {
                            Text("Light").font(.caption)
                        } maximumValueLabel: {
                            Text("Firm").font(.caption)
                        }
                        Text("A stroke starts at \(tipPercent.wrappedValue, specifier: "%.1f")% of full pressure.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text("Touch")
            }

            Section {
                Picker("Feel", selection: presetSelection) {
                    ForEach(Self.presets, id: \.curve) { Text($0.name).tag(Optional($0.curve)) }
                    if presetSelection.wrappedValue == nil { Text("Custom").tag(Double?.none) }
                }
                .pickerStyle(.segmented)
                LabeledContent("Curve") {
                    Slider(value: model.binding(\.pressureCurve), in: 0.3...2.5) {
                        EmptyView()
                    } minimumValueLabel: {
                        Text("Soft").font(.caption)
                    } maximumValueLabel: {
                        Text("Firm").font(.caption)
                    }
                }
                LabeledContent("Full pressure at") {
                    HStack {
                        Slider(value: model.binding(\.fullPressureAt), in: 0.3...1)
                        Text("\(Int(model.settings.fullPressureAt * 100))%")
                            .monospacedDigit().frame(width: 40, alignment: .trailing)
                    }
                }
                HStack(alignment: .top, spacing: 20) {
                    CurveGraph(settings: model.settings, live: model.live)
                        .frame(width: 180, height: 140)
                    PressureMeter(live: model.live)
                }
                .padding(.vertical, 4)
            } header: {
                Text("Pressure")
            } footer: {
                Text("Soft makes a light touch give a fuller line. Full pressure at sets how hard you must press for the thickest line.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section {
                TestCanvas().frame(height: 200)
            } header: {
                Text("Try it")
            }
        }
        .formStyle(.grouped)
    }

    private var tipPercent: Binding<Double> {
        Binding(
            get: { Double(model.settings.tipThreshold) / Double(DecoV2.maxPressure) * 100 },
            set: { model.settings.tipThreshold = max(2, Int(($0 / 100 * Double(DecoV2.maxPressure)).rounded())) }
        )
    }

    private var presetSelection: Binding<Double?> {
        Binding(
            get: {
                Self.presets.first { abs($0.curve - model.settings.pressureCurve) < 0.005 }?.curve
            },
            set: { if let curve = $0 { model.settings.pressureCurve = curve } }
        )
    }
}

/// Raw pressure (across) to pressure sent to apps (up), with the live pen position as a dot.
struct CurveGraph: View {
    let settings: DriverSettings
    let live: LiveReading

    var body: some View {
        Canvas { context, size in
            let rect = CGRect(origin: .zero, size: size).insetBy(dx: 1, dy: 1)
            context.stroke(Path(roundedRect: rect, cornerRadius: 6), with: .color(.secondary.opacity(0.35)))
            var curve = Path()
            for step in 0...100 {
                let raw = Double(step) / 100
                let out = PenPipeline.curve(raw: Int(raw * Double(DecoV2.maxPressure)), settings: settings)
                let point = CGPoint(x: rect.minX + raw * rect.width, y: rect.maxY - out * rect.height)
                if step == 0 { curve.move(to: point) } else { curve.addLine(to: point) }
            }
            context.stroke(curve, with: .color(.accentColor), lineWidth: 2)
            if live.tipDown {
                let dot = CGPoint(x: rect.minX + live.rawPressure * rect.width,
                                  y: rect.maxY - live.outputPressure * rect.height)
                context.fill(Path(ellipseIn: CGRect(x: dot.x - 4, y: dot.y - 4, width: 8, height: 8)),
                             with: .color(.primary))
            }
        }
        .accessibilityLabel("Pressure curve")
    }
}

struct PressureMeter: View {
    let live: LiveReading

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            bar("Your pressure", live.rawPressure)
            bar("Sent to apps", live.outputPressure)
            Text(state).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var state: String {
        if !live.inRange { return "Bring the pen near the tablet." }
        var parts = [live.tipDown ? "Touching" : "Hovering"]
        if live.lowerButton { parts.append("lower button") }
        if live.upperButton { parts.append("upper button") }
        return parts.joined(separator: ", ")
    }

    private func bar(_ title: String, _ value: Double) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(title).font(.caption)
                Spacer()
                Text("\(Int((value * 100).rounded()))%").font(.caption).monospacedDigit()
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(.quaternary)
                    Capsule().fill(Color.accentColor).frame(width: max(0, geo.size.width * value))
                }
            }
            .frame(height: 6)
        }
    }
}
