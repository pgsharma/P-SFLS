import SwiftUI

struct InspectorSidebar: View {
    @ObservedObject var model: SimulationModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("PROBLEM DECK")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Picker("", selection: Binding(
                        get: { model.preset },
                        set: { model.applyPreset($0) }
                    )) {
                        ForEach(DeckPreset.allCases) { p in
                            Text(p.rawValue).tag(p)
                        }
                    }
                    .labelsHidden()
                }

                Divider()

                VStack(alignment: .leading, spacing: 6) {
                    Text("LASER & BELT STAGE")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)

                    ParamSlider(
                        label: "Feed",
                        value: $model.deck.stage.feedMPerMin,
                        range: 10...60,
                        step: 1,
                        format: "%.0f m/min",
                        onChange: model.markCustomAndRecompute
                    )
                    ParamSlider(
                        label: "Accel",
                        value: $model.deck.stage.accelG,
                        range: 1.0...6.0,
                        step: 0.25,
                        format: "%.2f g",
                        onChange: model.markCustomAndRecompute
                    )
                    ParamSlider(
                        label: "Belt k",
                        value: $model.deck.stage.beltStiffnessKNPerMM,
                        range: 0.8...2.5,
                        step: 0.1,
                        format: "%.1f kN/mm",
                        onChange: model.markCustomAndRecompute
                    )
                    ParamSlider(
                        label: "Head mass",
                        value: $model.deck.stage.stageMassKg,
                        range: 0.5...2.5,
                        step: 0.1,
                        format: "%.1f kg",
                        onChange: model.markCustomAndRecompute
                    )
                    Toggle("ZV two-step shaping", isOn: Binding(
                        get: { model.deck.stage.inputShaping },
                        set: { model.deck.stage.inputShaping = $0; model.markCustomAndRecompute() }
                    ))
                    .font(.system(size: 12))
                }

                Divider()

                VStack(alignment: .leading, spacing: 6) {
                    Text("NEST & PRESS CLEARANCES")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)

                    ParamSlider(
                        label: "Sleeve gap",
                        value: Binding(
                            get: { model.deck.cell.sleeveRadialClearanceMM * 1e3 },
                            set: { model.deck.cell.sleeveRadialClearanceMM = $0 * 1e-3; model.markCustomAndRecompute() }
                        ),
                        range: 20...600,
                        step: 5,
                        format: "%.0f µm/side",
                        onChange: {}
                    )
                    ParamSlider(
                        label: "Post gap",
                        value: Binding(
                            get: { model.deck.cell.postRadialClearanceMM * 1e3 },
                            set: { model.deck.cell.postRadialClearanceMM = $0 * 1e-3; model.markCustomAndRecompute() }
                        ),
                        range: 20...600,
                        step: 5,
                        format: "%.0f µm/side",
                        onChange: {}
                    )
                    ParamSlider(
                        label: "Press temp",
                        value: $model.deck.press.platenTempC,
                        range: 225...250,
                        step: 1,
                        format: "%.0f °C",
                        onChange: model.markCustomAndRecompute
                    )
                    ParamSlider(
                        label: "Clamp",
                        value: $model.deck.press.clampPressureMPa,
                        range: 1.0...5.0,
                        step: 0.25,
                        format: "%.2f MPa",
                        onChange: model.markCustomAndRecompute
                    )
                }

                Divider()

                VStack(alignment: .leading, spacing: 5) {
                    Text("SOLVER SUMMARY")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)

                    let s = model.result.summary
                    MetricRow(
                        label: "Off-path error",
                        value: String(format: "%.1f µm", s.maxOffPathUm),
                        status: s.maxOffPathUm <= 20.0 ? .ok : .warn
                    )
                    MetricRow(
                        label: "Motor RMS / peak",
                        value: String(format: "%.0f / %.0f N", s.rmsForceN, s.peakForceN),
                        status: s.rmsForceN <= s.continuousForceLimitN ? .ok : .warn
                    )
                    MetricRow(
                        label: "Cut / sheet",
                        value: String(format: "%.2f s (%.1f m)", s.laserCutPerSheetS, s.stackingMinutes),
                        status: .neutral
                    )
                    MetricRow(
                        label: "Heat-up to 220 °C",
                        value: String(format: "%.0f s (%.1f m)", s.heatUpS, s.heatUpS / 60.0),
                        status: s.heatUpS <= 100.0 ? .ok : .warn
                    )
                    MetricRow(
                        label: "20 µm ref / faces",
                        value: String(format: "%.0f s / %.0f s", s.tightFit20umRefS, s.facesOnlyRefS),
                        status: .neutral
                    )
                    MetricRow(
                        label: "Press force",
                        value: String(format: "%.2f kN stator", s.statorPressForceKN),
                        status: .neutral
                    )
                    MetricRow(
                        label: "Total cycle",
                        value: String(format: "%.1f min", s.totalCycleMinutes),
                        status: .neutral
                    )
                }

                if let msg = model.statusMessage {
                    Text(msg)
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .padding(.top, 4)
                }
            }
            .padding(14)
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

struct ParamSlider: View {
    let label: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    let format: String
    let onChange: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(label)
                    .font(.system(size: 11.5))
                Spacer()
                Text(String(format: format, value))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            Slider(value: $value, in: range, step: step)
                .controlSize(.small)
                .onChange(of: value) { _, _ in onChange() }
        }
    }
}

enum MetricStatus { case ok, warn, neutral }

struct MetricRow: View {
    let label: String
    let value: String
    let status: MetricStatus

    var body: some View {
        HStack {
            Text(label)
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(color)
        }
    }

    private var color: Color {
        switch status {
        case .ok: return .green
        case .warn: return .orange
        case .neutral: return .primary
        }
    }
}
