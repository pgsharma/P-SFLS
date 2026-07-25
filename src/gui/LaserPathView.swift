import SwiftUI

struct LaserPathView: View {
    @ObservedObject var model: SimulationModel

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { _ in
                Canvas { ctx, size in
                    drawScene(ctx: ctx, size: size)
                }
                .background(Color(nsColor: .textBackgroundColor))
            }

            Divider()

            // Compact bottom transport bar
            HStack(spacing: 12) {
                Button(action: model.togglePlay) {
                    Image(systemName: model.isPlaying ? "pause.fill" : "play.fill")
                        .frame(width: 16)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button(action: model.resetPlayback) {
                    Image(systemName: "backward.end.fill")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Slider(
                    value: $model.currentTimeS,
                    in: 0...max(0.01, model.playbackDurationS)
                )

                Text(String(format: "%.2f / %.2f s", model.currentTimeS, model.playbackDurationS))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .frame(width: 105, alignment: .trailing)

                Toggle("4-Station Strip", isOn: $model.showFullStrip)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 11))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(.bar)
        }
    }

    private func drawScene(ctx: GraphicsContext, size: CGSize) {
        if model.showFullStrip {
            drawFullStrip(ctx: ctx, size: size)
        } else {
            drawCuttingStation(ctx: ctx, size: size)
        }
    }

    private func drawCuttingStation(ctx: GraphicsContext, size: CGSize) {
        let lam = model.deck.lamination
        let cell = model.deck.cell
        let spanMM = max(cell.stripWidthMM, cell.nestSleeveBoreMM(for: lam) + 28.0)
        let pad: CGFloat = 34
        let usableW = max(100, size.width - 2 * pad)
        let usableH = max(100, size.height - 2 * pad)
        let scale = min(usableW, usableH) / CGFloat(spanMM)
        let cx = size.width * 0.5
        let cy = size.height * 0.5

        func pt(_ xMM: Double, _ yMM: Double) -> CGPoint {
            CGPoint(x: cx + CGFloat(xMM) * scale, y: cy - CGFloat(yMM) * scale)
        }

        // Subtle engineering grid (every 10 mm)
        let halfGrid = Int(spanMM * 0.6 / 10.0) * 10
        var gridPath = Path()
        for g in stride(from: -halfGrid, through: halfGrid, by: 10) {
            let p1 = pt(Double(g), Double(-halfGrid))
            let p2 = pt(Double(g), Double(halfGrid))
            gridPath.move(to: p1); gridPath.addLine(to: p2)
            let q1 = pt(Double(-halfGrid), Double(g))
            let q2 = pt(Double(halfGrid), Double(g))
            gridPath.move(to: q1); gridPath.addLine(to: q2)
        }
        ctx.stroke(gridPath, with: .color(.secondary.opacity(0.10)), lineWidth: 0.5)

        // Strip boundaries (150 mm strip width)
        let stripHalfW = CGFloat(cell.stripWidthMM * 0.5) * scale
        let stripRect = CGRect(x: cx - stripHalfW, y: 0, width: stripHalfW * 2, height: size.height)
        ctx.fill(Path(stripRect), with: .color(.secondary.opacity(0.05)))
        var stripEdges = Path()
        stripEdges.move(to: CGPoint(x: stripRect.minX, y: 0))
        stripEdges.addLine(to: CGPoint(x: stripRect.minX, y: size.height))
        stripEdges.move(to: CGPoint(x: stripRect.maxX, y: 0))
        stripEdges.addLine(to: CGPoint(x: stripRect.maxX, y: size.height))
        ctx.stroke(stripEdges, with: .color(.secondary.opacity(0.35)), style: StrokeStyle(lineWidth: 1, dash: [5, 4]))

        // Stacking sleeve reference circle (dashed)
        let sleeveR = CGFloat(cell.nestSleeveBoreMM(for: lam) * 0.5) * scale
        let sleeveRect = CGRect(x: cx - sleeveR, y: cy - sleeveR, width: sleeveR * 2, height: sleeveR * 2)
        ctx.stroke(Path(ellipseIn: sleeveRect), with: .color(.orange.opacity(0.55)), style: StrokeStyle(lineWidth: 1.2, dash: [4, 3]))

        // Press bore post reference circle (dashed)
        let postR = CGFloat(cell.pressPostODMM(for: lam) * 0.5) * scale
        let postRect = CGRect(x: cx - postR, y: cy - postR, width: postR * 2, height: postR * 2)
        ctx.stroke(Path(ellipseIn: postRect), with: .color(.red.opacity(0.45)), style: StrokeStyle(lineWidth: 1.0, dash: [3, 3]))

        // Uncut faint contour outlines
        for id in ContourID.allCases {
            let pts = model.contours.pointsMM(for: id)
            guard pts.count >= 2 else { continue }
            var p = Path()
            p.move(to: pt(pts[0].x, pts[0].y))
            for k in 1..<pts.count { p.addLine(to: pt(pts[k].x, pts[k].y)) }
            p.closeSubpath()
            ctx.stroke(p, with: .color(.secondary.opacity(0.28)), lineWidth: 1.0)
        }

        // Micro-tab markers (3 tabs at 0.5 rad + 120 deg intervals on stator OD)
        let rTab = lam.statorODMM * 0.5
        for k in 0..<cell.tabCount {
            let a = 0.5 + Double(k) * 2.0 * .pi / Double(max(1, cell.tabCount))
            let tp = pt(rTab * cos(a), rTab * sin(a))
            ctx.fill(Path(ellipseIn: CGRect(x: tp.x - 3, y: tp.y - 3, width: 6, height: 6)), with: .color(.orange))
        }

        // Live laser-cut kerf trail up to currentSampleIndex
        let samples = model.result.playback
        let curIdx = model.currentSampleIndex
        if curIdx > 1 {
            var cutPath = Path()
            var rapidPath = Path()
            var inCut = false
            var inRapid = false

            for i in 1...curIdx {
                let s0 = samples[i - 1]
                let s1 = samples[i]
                let p0 = pt(s0.xM * 1e3, s0.yM * 1e3)
                let p1 = pt(s1.xM * 1e3, s1.yM * 1e3)
                if s1.laserOn {
                    if !inCut { cutPath.move(to: p0); inCut = true }
                    cutPath.addLine(to: p1)
                    inRapid = false
                } else {
                    if !inRapid { rapidPath.move(to: p0); inRapid = true }
                    rapidPath.addLine(to: p1)
                    inCut = false
                }
            }

            ctx.stroke(rapidPath, with: .color(.secondary.opacity(0.28)), style: StrokeStyle(lineWidth: 0.8, dash: [3, 3]))
            ctx.stroke(cutPath, with: .color(.blue), lineWidth: 1.7)
        }

        // Active laser nozzle & spark
        if let cur = model.currentSample {
            let np = pt(cur.xM * 1e3, cur.yM * 1e3)
            if cur.laserOn {
                ctx.fill(Path(ellipseIn: CGRect(x: np.x - 10, y: np.y - 10, width: 20, height: 20)), with: .color(.orange.opacity(0.25)))
                ctx.fill(Path(ellipseIn: CGRect(x: np.x - 4.5, y: np.y - 4.5, width: 9, height: 9)), with: .color(.red))
            } else {
                ctx.stroke(Path(ellipseIn: CGRect(x: np.x - 5, y: np.y - 5, width: 10, height: 10)), with: .color(.primary), lineWidth: 1.5)
            }

            // Live coordinate / speed HUD (top-left)
            let hud = String(
                format: "%@ | X %+6.2f mm  Y %+6.2f mm | v %4.1f m/min | %@",
                cur.contour.displayName,
                cur.xM * 1e3, cur.yM * 1e3,
                cur.speedMPerS * 60.0,
                cur.laserOn ? "LASER ON" : "RAPID"
            )
            ctx.draw(
                Text(hud).font(.system(size: 11, weight: .medium, design: .monospaced)).foregroundColor(.primary),
                at: CGPoint(x: 12, y: 14),
                anchor: .topLeading
            )
        }

        // Legend (bottom-left)
        let legend = String(
            format: "Heated sleeve Ø%.2f (+%.0f µm/side)   Bore post Ø%.2f (−%.0f µm/side)",
            cell.nestSleeveBoreMM(for: lam), cell.sleeveRadialClearanceMM * 1e3,
            cell.pressPostODMM(for: lam), cell.postRadialClearanceMM * 1e3
        )
        ctx.draw(
            Text(legend).font(.system(size: 10.5, design: .monospaced)).foregroundColor(.secondary),
            at: CGPoint(x: 12, y: size.height - 12),
            anchor: .bottomLeading
        )
    }

    private func drawFullStrip(ctx: GraphicsContext, size: CGSize) {
        let cell = model.deck.cell
        let lam = model.deck.lamination
        let stations: [(String, Double, Color)] = [
            ("1. Laser Cut", -1.5 * cell.stripPitchMM, .blue),
            ("2. Rotor Nest", -0.5 * cell.stripPitchMM, .teal),
            ("3. Scrap Chute", 0.5 * cell.stripPitchMM, .secondary),
            ("4. Stator Nest", 1.5 * cell.stripPitchMM, .orange)
        ]

        let totalLenMM = cell.stripPitchMM * 4.4
        let pad: CGFloat = 32
        let scale = min((size.width - 2 * pad) / CGFloat(totalLenMM), (size.height - 2 * pad) / CGFloat(cell.stripWidthMM + 60))
        let cx = size.width * 0.5
        let cy = size.height * 0.5

        // Strip rectangle along X
        let stripW = CGFloat(totalLenMM) * scale
        let stripH = CGFloat(cell.stripWidthMM) * scale
        let stripRect = CGRect(x: cx - stripW * 0.5, y: cy - stripH * 0.5, width: stripW, height: stripH)
        ctx.fill(Path(stripRect), with: .color(.secondary.opacity(0.08)))
        ctx.stroke(Path(stripRect), with: .color(.secondary.opacity(0.45)), lineWidth: 1.2)

        for (idx, st) in stations.enumerated() {
            let sx = cx + CGFloat(st.1) * scale
            // Station boundary
            let rOut = CGFloat(lam.statorODMM * 0.5) * scale
            let rRot = CGFloat(lam.rotorODMM * 0.5) * scale
            let rBore = CGFloat(lam.statorBoreMM * 0.5) * scale

            if idx == 0 {
                // Active cutting station
                ctx.stroke(Path(ellipseIn: CGRect(x: sx - rOut, y: cy - rOut, width: rOut * 2, height: rOut * 2)), with: .color(.blue), lineWidth: 1.5)
                ctx.stroke(Path(ellipseIn: CGRect(x: sx - rBore, y: cy - rBore, width: rBore * 2, height: rBore * 2)), with: .color(.blue.opacity(0.7)), lineWidth: 1.2)
                ctx.stroke(Path(ellipseIn: CGRect(x: sx - rRot, y: cy - rRot, width: rRot * 2, height: rRot * 2)), with: .color(.teal), lineWidth: 1.2)
                if let cur = model.currentSample {
                    let np = CGPoint(x: sx + CGFloat(cur.xM * 1e3) * scale, y: cy - CGFloat(cur.yM * 1e3) * scale)
                    ctx.fill(Path(ellipseIn: CGRect(x: np.x - 4, y: np.y - 4, width: 8, height: 8)), with: .color(cur.laserOn ? .red : .primary))
                }
            } else if idx == 1 {
                // Rotor dropped into rotor sleeve
                let rSleeve = CGFloat(31.5) * scale
                ctx.fill(Path(ellipseIn: CGRect(x: sx - rSleeve, y: cy - rSleeve, width: rSleeve * 2, height: rSleeve * 2)), with: .color(.teal.opacity(0.18)))
                ctx.stroke(Path(ellipseIn: CGRect(x: sx - rSleeve, y: cy - rSleeve, width: rSleeve * 2, height: rSleeve * 2)), with: .color(.teal), lineWidth: 1.4)
                ctx.stroke(Path(ellipseIn: CGRect(x: sx - rOut, y: cy - rOut, width: rOut * 2, height: rOut * 2)), with: .color(.secondary.opacity(0.45)), lineWidth: 1.0)
            } else if idx == 2 {
                // Scrap chute drops spider piece between rotor and stator
                let rChute = CGFloat(42.0) * scale
                ctx.stroke(Path(ellipseIn: CGRect(x: sx - rChute, y: cy - rChute, width: rChute * 2, height: rChute * 2)), with: .color(.secondary), style: StrokeStyle(lineWidth: 1.2, dash: [4, 3]))
                ctx.stroke(Path(ellipseIn: CGRect(x: sx - rOut, y: cy - rOut, width: rOut * 2, height: rOut * 2)), with: .color(.secondary.opacity(0.45)), lineWidth: 1.0)
            } else {
                // Stator drops into stacking sleeve
                let rSleeve = CGFloat(cell.nestSleeveBoreMM(for: lam) * 0.5) * scale
                ctx.fill(Path(ellipseIn: CGRect(x: sx - rSleeve, y: cy - rSleeve, width: rSleeve * 2, height: rSleeve * 2)), with: .color(.orange.opacity(0.18)))
                ctx.stroke(Path(ellipseIn: CGRect(x: sx - rSleeve, y: cy - rSleeve, width: rSleeve * 2, height: rSleeve * 2)), with: .color(.orange), lineWidth: 1.6)
                ctx.stroke(Path(ellipseIn: CGRect(x: sx - rOut, y: cy - rOut, width: rOut * 2, height: rOut * 2)), with: .color(.blue), lineWidth: 1.1)
            }

            ctx.draw(
                Text(st.0).font(.system(size: 11, weight: .semibold)).foregroundColor(st.2),
                at: CGPoint(x: sx, y: stripRect.minY - 14),
                anchor: .bottom
            )
        }

        ctx.draw(
            Text(String(format: "0.20 mm coated electrical steel · %.0f mm strip · %.0f mm pitch (feed →)", cell.stripWidthMM, cell.stripPitchMM))
                .font(.system(size: 11, design: .monospaced)).foregroundColor(.secondary),
            at: CGPoint(x: cx, y: stripRect.maxY + 18),
            anchor: .top
        )
    }
}
