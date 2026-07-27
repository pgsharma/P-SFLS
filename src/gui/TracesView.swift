import SwiftUI

struct TracesView: View {
    @ObservedObject var model: SimulationModel

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                let dyn = model.result.dynamics
                let th = model.result.thermal

                TracePlotCard(
                    title: "Contour Off-Path Error (24-slot stator inner outline)",
                    subtitle: String(format: "Max %.1f µm  |  Spec limit 20.0 µm  |  f_n = %.0f Hz", dyn.maxOffPathUm, dyn.beltRingingHz),
                    xUnit: "s",
                    yUnit: "µm",
                    series: [
                        PlotSeries(
                            name: "Off-path",
                            color: dyn.maxOffPathUm <= 20.0 ? .blue : .orange,
                            dashed: false,
                            points: dyn.trace.map { ($0.timeS, $0.offPathUm) }
                        )
                    ],
                    hLines: [
                        PlotHLine(value: 20.0, label: "20 µm limit", color: .red)
                    ]
                )

                TracePlotCard(
                    title: "Belt-Stage Motor Drive Force (max axis)",
                    subtitle: String(format: "RMS %.1f N  |  Peak %.1f N  |  Continuous %.0f N  |  Peak rating %.0f N",
                                     dyn.rmsForceN, dyn.peakForceN, dyn.continuousLimitN, dyn.peakLimitN),
                    xUnit: "s",
                    yUnit: "N",
                    series: [
                        PlotSeries(
                            name: "Motor force",
                            color: .teal,
                            dashed: false,
                            points: dyn.trace.map { ($0.timeS, $0.forceN) }
                        )
                    ],
                    hLines: [
                        PlotHLine(value: dyn.continuousLimitN, label: String(format: "%.0f N cont", dyn.continuousLimitN), color: .orange)
                    ]
                )

                TracePlotCard(
                    title: "Hot-Press Core Temperature (2D Axisymmetric FV)",
                    subtitle: String(format: "Heat-up %.1f s  |  20 µm ref %.1f s  |  Faces %.0f s",
                                     th.heatUpS, th.tightFit20umRefS, th.facesOnlyRefS),
                    xUnit: "s",
                    yUnit: "°C",
                    series: [
                        PlotSeries(
                            name: "Min (coldest core)",
                            color: .red,
                            dashed: false,
                            points: th.curve.map { ($0.timeS, $0.minTempC) }
                        ),
                        PlotSeries(
                            name: "Mean stack",
                            color: .orange,
                            dashed: true,
                            points: th.curve.map { ($0.timeS, $0.avgTempC) }
                        )
                    ],
                    hLines: [
                        PlotHLine(value: model.deck.press.targetCoreTempC, label: String(format: "%.0f °C target", model.deck.press.targetCoreTempC), color: .green)
                    ]
                )
            }
            .padding(14)
        }
        .background(Color(nsColor: .textBackgroundColor))
    }
}

struct PlotSeries {
    let name: String
    let color: Color
    let dashed: Bool
    let points: [(Double, Double)]
}

struct PlotHLine {
    let value: Double
    let label: String
    let color: Color
}

struct TracePlotCard: View {
    let title: String
    let subtitle: String
    let xUnit: String
    let yUnit: String
    let series: [PlotSeries]
    let hLines: [PlotHLine]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                    .font(.system(size: 12.5, weight: .semibold))
                Spacer()
                Text(subtitle)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
            }

            Canvas { ctx, size in
                drawPlot(ctx: ctx, size: size)
            }
            .frame(height: 155)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.22), lineWidth: 1))
        }
    }

    private func drawPlot(ctx: GraphicsContext, size: CGSize) {
        let padL: CGFloat = 46
        let padR: CGFloat = 28
        let padT: CGFloat = 12
        let padB: CGFloat = 24
        let w = max(40, size.width - padL - padR)
        let h = max(40, size.height - padT - padB)

        let allPts = series.flatMap { $0.points }
        guard !allPts.isEmpty else { return }

        let xMax = max(1e-3, allPts.map { $0.0 }.max() ?? 1.0)
        var yMax = allPts.map { $0.1 }.max() ?? 1.0
        for hl in hLines { yMax = max(yMax, hl.value) }
        yMax = max(1.0, yMax * 1.12)

        func mapX(_ x: Double) -> CGFloat { padL + CGFloat(x / xMax) * w }
        func mapY(_ y: Double) -> CGFloat { padT + h - CGFloat(y / yMax) * h }

        // Horizontal gridlines
        for step in 0...4 {
            let yVal = yMax * Double(step) / 4.0
            let yy = mapY(yVal)
            var g = Path()
            g.move(to: CGPoint(x: padL, y: yy))
            g.addLine(to: CGPoint(x: padL + w, y: yy))
            ctx.stroke(g, with: .color(.secondary.opacity(0.15)), lineWidth: 0.7)
            ctx.draw(
                Text(String(format: "%.0f", yVal)).font(.system(size: 9.5, design: .monospaced)).foregroundColor(.secondary),
                at: CGPoint(x: padL - 5, y: yy),
                anchor: .trailing
            )
        }

        // X-axis ticks
        for step in 0...4 {
            let xVal = xMax * Double(step) / 4.0
            let xx = mapX(xVal)
            ctx.draw(
                Text(String(format: "%.1f %@", xVal, xUnit)).font(.system(size: 9.5, design: .monospaced)).foregroundColor(.secondary),
                at: CGPoint(x: xx, y: padT + h + 6),
                anchor: .top
            )
        }

        // Limit reference lines
        for hl in hLines {
            let yy = mapY(hl.value)
            var lp = Path()
            lp.move(to: CGPoint(x: padL, y: yy))
            lp.addLine(to: CGPoint(x: padL + w, y: yy))
            ctx.stroke(lp, with: .color(hl.color.opacity(0.75)), style: StrokeStyle(lineWidth: 1.1, dash: [5, 4]))
            ctx.draw(
                Text(hl.label).font(.system(size: 9.5, weight: .semibold, design: .monospaced)).foregroundColor(hl.color),
                at: CGPoint(x: padL + w - 4, y: yy - 3),
                anchor: .bottomTrailing
            )
        }

        // Plot series
        for s in series where s.points.count >= 2 {
            var p = Path()
            p.move(to: CGPoint(x: mapX(s.points[0].0), y: mapY(s.points[0].1)))
            for pt in s.points.dropFirst() {
                p.addLine(to: CGPoint(x: mapX(pt.0), y: mapY(pt.1)))
            }
            let style = s.dashed ? StrokeStyle(lineWidth: 1.4, dash: [4, 3]) : StrokeStyle(lineWidth: 1.6)
            ctx.stroke(p, with: .color(s.color), style: style)
        }

        // Y-axis unit label
        ctx.draw(
            Text(yUnit).font(.system(size: 9.5, design: .monospaced)).foregroundColor(.secondary),
            at: CGPoint(x: 8, y: padT),
            anchor: .topLeading
        )
    }
}
