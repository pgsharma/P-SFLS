import SwiftUI

struct CrossSectionView: View {
    @ObservedObject var model: SimulationModel
    @State private var showDropStage: Bool = false

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { _ in
                Canvas { ctx, size in
                    if showDropStage {
                        drawDropInSection(ctx: ctx, size: size)
                    } else {
                        drawHotPressThermalSection(ctx: ctx, size: size)
                    }
                }
                .background(Color(nsColor: .textBackgroundColor))
            }

            Divider()

            HStack(spacing: 12) {
                Picker("", selection: $showDropStage) {
                    Text("Hot Press (2D FV)").tag(false)
                    Text("Sheet Drop-In").tag(true)
                }
                .pickerStyle(.segmented)
                .frame(width: 240)

                if !showDropStage {
                    Button(action: model.togglePlay) {
                        Image(systemName: model.isPlaying ? "pause.fill" : "play.fill")
                            .frame(width: 16)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Slider(value: $model.thermalProgress, in: 0...1)

                    let frame = currentFrame
                    Text(String(format: "t = %5.1f s | min %5.1f °C", frame?.timeS ?? 0.0, frame?.minTempC ?? model.deck.press.ambientTempC))
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .frame(width: 185, alignment: .trailing)
                } else {
                    Spacer()
                    let lay = model.result.laydown
                    Text(String(format: "Droop %.2f mm · Tab shear %.1f N · Settle %.0f ms (20 µm)",
                                lay.statorDroopMM, lay.tabShearForceN, lay.settle20umMs))
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(.bar)
        }
    }

    private var currentFrame: ThermalFieldFrame? {
        let frames = model.result.thermal.frames
        guard !frames.isEmpty else { return nil }
        let idx = min(frames.count - 1, max(0, Int(round(model.thermalProgress * Double(frames.count - 1)))))
        return frames[idx]
    }

    private func drawHotPressThermalSection(ctx: GraphicsContext, size: CGSize) {
        let lam = model.deck.lamination
        let cell = model.deck.cell
        let th = model.result.thermal
        let frame = currentFrame

        let cx = size.width * 0.36
        let cy = size.height * 0.54
        let unitW = min(size.width * 0.44, size.height * 0.86) / 148.0   // px per mm (radial)
        let unitH = min(size.height * 0.36, 150.0) / CGFloat(max(10.0, lam.stackHeightMM))

        let stackH = CGFloat(lam.stackHeightMM) * unitH
        let stackTop = cy - stackH * 0.5
        let stackBot = cy + stackH * 0.5

        let rInPx = CGFloat(lam.statorBoreMM * 0.5) * unitW
        let rOutPx = CGFloat(lam.statorODMM * 0.5) * unitW

        // Visually amplify tiny clearances cleanly (still strictly proportional to actual gap)
        let visGapOut = max(2.0, min(22.0, CGFloat(cell.sleeveRadialClearanceMM * 1e3) * 0.042))
        let visGapIn = max(2.0, min(22.0, CGFloat(cell.postRadialClearanceMM * 1e3) * 0.042))

        let sleeveInnerL = cx - rOutPx - visGapOut
        let sleeveInnerR = cx + rOutPx + visGapOut
        let sleeveWall: CGFloat = 34
        let postHalfW = max(16.0, rInPx - visGapIn)

        // Centerline
        var cl = Path()
        cl.move(to: CGPoint(x: cx, y: 24))
        cl.addLine(to: CGPoint(x: cx, y: size.height - 28))
        ctx.stroke(cl, with: .color(.secondary.opacity(0.35)), style: StrokeStyle(lineWidth: 1, dash: [6, 4]))

        // Outer heated stacking sleeve
        let sleeveTop = stackTop - 16
        let sleeveH = stackH + 44
        let sleeveColor: Color = model.deck.press.heatedSleeve ? .orange : .secondary
        let leftSleeve = CGRect(x: sleeveInnerL - sleeveWall, y: sleeveTop, width: sleeveWall, height: sleeveH)
        let rightSleeve = CGRect(x: sleeveInnerR, y: sleeveTop, width: sleeveWall, height: sleeveH)
        ctx.fill(Path(leftSleeve), with: .color(sleeveColor.opacity(0.16)))
        ctx.fill(Path(rightSleeve), with: .color(sleeveColor.opacity(0.16)))
        ctx.stroke(Path(leftSleeve), with: .color(sleeveColor), lineWidth: 1.4)
        ctx.stroke(Path(rightSleeve), with: .color(sleeveColor), lineWidth: 1.4)

        // Lift platform seated on hard stop
        let platW = (rOutPx - 4) * 2
        let platRect = CGRect(x: cx - platW * 0.5, y: stackBot, width: platW, height: 22)
        ctx.fill(Path(platRect), with: .color(.secondary.opacity(0.20)))
        ctx.stroke(Path(platRect), with: .color(.primary.opacity(0.65)), lineWidth: 1.2)
        let stemRect = CGRect(x: cx - 18, y: platRect.maxY, width: 36, height: 24)
        ctx.fill(Path(stemRect), with: .color(.secondary.opacity(0.20)))
        ctx.stroke(Path(stemRect), with: .color(.primary.opacity(0.65)), lineWidth: 1.2)

        // Upper heated platen + bore post
        let padColor: Color = .orange
        let padTopRect = CGRect(x: cx - platW * 0.5, y: stackTop - 44, width: platW, height: 44)
        ctx.fill(Path(padTopRect), with: .color(padColor.opacity(0.22)))
        ctx.stroke(Path(padTopRect), with: .color(padColor), lineWidth: 1.5)

        let postColor: Color = model.deck.press.heatedBorePost ? .orange : .secondary
        let postRect = CGRect(x: cx - postHalfW, y: stackTop, width: postHalfW * 2, height: stackH + 4)
        ctx.fill(Path(postRect), with: .color(postColor.opacity(0.18)))
        ctx.stroke(Path(postRect), with: .color(postColor), lineWidth: 1.4)

        // Air gap highlights (outer + inner)
        let gapColor: Color = cell.sleeveRadialClearanceMM > 0.06 ? .red : .green
        ctx.fill(Path(CGRect(x: sleeveInnerL, y: stackTop, width: visGapOut, height: stackH)), with: .color(gapColor.opacity(0.22)))
        ctx.fill(Path(CGRect(x: cx + rOutPx, y: stackTop, width: visGapOut, height: stackH)), with: .color(gapColor.opacity(0.22)))

        let postGapColor: Color = cell.postRadialClearanceMM > 0.06 ? .red : .green
        ctx.fill(Path(CGRect(x: cx - rInPx, y: stackTop, width: visGapIn, height: stackH)), with: .color(postGapColor.opacity(0.22)))
        ctx.fill(Path(CGRect(x: cx + postHalfW, y: stackTop, width: visGapIn, height: stackH)), with: .color(postGapColor.opacity(0.22)))

        // 2D (r, z) Finite-Volume Thermal Field inside both stator cross-section rectangles
        let statorW = rOutPx - rInPx
        if let f = frame, f.nr > 0, f.nz > 0 {
            let cellW = statorW / CGFloat(f.nr)
            let cellH = stackH / CGFloat(f.nz)
            let tMin = model.deck.press.ambientTempC
            let tMax = max(tMin + 1.0, model.deck.press.platenTempC)

            for i in 0..<f.nr {
                for j in 0..<f.nz {
                    let temp = f.tempsC[i * f.nz + j]
                    let u = min(1.0, max(0.0, (temp - tMin) / (tMax - tMin)))
                    let col = thermalColor(u)
                    let yCell = stackBot - CGFloat(j + 1) * cellH

                    // Right half (r increases rightward from rIn to rOut)
                    let rx = cx + rInPx + CGFloat(i) * cellW
                    ctx.fill(Path(CGRect(x: rx, y: yCell, width: cellW + 0.5, height: cellH + 0.5)), with: .color(col))

                    // Left half (mirrored)
                    let lx = cx - rInPx - CGFloat(i + 1) * cellW
                    ctx.fill(Path(CGRect(x: lx, y: yCell, width: cellW + 0.5, height: cellH + 0.5)), with: .color(col))
                }
            }
        }

        // Crisp borders around the two stator sections
        ctx.stroke(Path(CGRect(x: cx - rOutPx, y: stackTop, width: statorW, height: stackH)), with: .color(.primary), lineWidth: 1.4)
        ctx.stroke(Path(CGRect(x: cx + rInPx, y: stackTop, width: statorW, height: stackH)), with: .color(.primary), lineWidth: 1.4)

        // Labels & dimension callouts
        ctx.draw(
            Text(String(format: "Heated platen · %.0f °C · %.2f MPa (%.2f kN)", model.deck.press.platenTempC, model.deck.press.clampPressureMPa, th.statorForceKN))
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .foregroundColor(.primary),
            at: CGPoint(x: cx, y: padTopRect.minY - 12),
            anchor: .bottom
        )

        ctx.draw(
            Text(String(format: "Bore post Ø%.2f", cell.pressPostODMM(for: lam)))
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundColor(.primary),
            at: CGPoint(x: cx, y: cy),
            anchor: .center
        )

        ctx.draw(
            Text("Sleeve")
                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                .foregroundColor(.primary),
            at: CGPoint(x: leftSleeve.midX, y: cy),
            anchor: .center
        )

        // Right-side engineering callouts (with clear room before the colorbar)
        let calloutX = rightSleeve.maxX + 16
        let gapOutUm = cell.sleeveRadialClearanceMM * 1e3
        let gapInUm = cell.postRadialClearanceMM * 1e3

        ctx.draw(
            Text(String(format: "Outer gap: %.0f µm", gapOutUm))
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .foregroundColor(gapColor),
            at: CGPoint(x: calloutX, y: stackTop + 8),
            anchor: .leading
        )
        ctx.draw(
            Text(String(format: "h_out = %.0f W/m²·K", th.outerConductanceWPerM2K))
                .font(.system(size: 10, design: .monospaced))
                .foregroundColor(.secondary),
            at: CGPoint(x: calloutX, y: stackTop + 23),
            anchor: .leading
        )

        ctx.draw(
            Text(String(format: "Bore gap:  %.0f µm", gapInUm))
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .foregroundColor(postGapColor),
            at: CGPoint(x: calloutX, y: stackTop + 52),
            anchor: .leading
        )
        ctx.draw(
            Text(String(format: "h_in  = %.0f W/m²·K", th.innerConductanceWPerM2K))
                .font(.system(size: 10, design: .monospaced))
                .foregroundColor(.secondary),
            at: CGPoint(x: calloutX, y: stackTop + 67),
            anchor: .leading
        )

        ctx.draw(
            Text(String(format: "Heat-up: %.1f s", th.heatUpS))
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .foregroundColor(.primary),
            at: CGPoint(x: calloutX, y: stackTop + 98),
            anchor: .leading
        )
        ctx.draw(
            Text(String(format: "20 µm ref: %.0f s (%.1f×)", th.tightFit20umRefS, th.heatUpS / max(1.0, th.tightFit20umRefS)))
                .font(.system(size: 10, design: .monospaced))
                .foregroundColor(.secondary),
            at: CGPoint(x: calloutX, y: stackTop + 113),
            anchor: .leading
        )

        // Colorbar legend (far right)
        let barW: CGFloat = 12
        let barH: CGFloat = 130
        let barX = size.width - 52
        let barY = max(44, cy - barH * 0.5)
        let steps = 40
        for s in 0..<steps {
            let u = Double(s) / Double(steps - 1)
            let y0 = barY + barH * CGFloat(1.0 - Double(s + 1) / Double(steps))
            ctx.fill(Path(CGRect(x: barX, y: y0, width: barW, height: barH / CGFloat(steps) + 0.5)), with: .color(thermalColor(u)))
        }
        ctx.stroke(Path(CGRect(x: barX, y: barY, width: barW, height: barH)), with: .color(.secondary), lineWidth: 0.8)
        ctx.draw(Text(String(format: "%.0f°", model.deck.press.platenTempC)).font(.system(size: 10, design: .monospaced)), at: CGPoint(x: barX + barW + 4, y: barY + 4), anchor: .leading)
        ctx.draw(Text(String(format: "%.0f°", model.deck.press.targetCoreTempC)).font(.system(size: 10, design: .monospaced)).foregroundColor(.orange), at: CGPoint(x: barX + barW + 4, y: barY + barH * 0.12 + 12), anchor: .leading)
        ctx.draw(Text(String(format: "%.0f°", model.deck.press.ambientTempC)).font(.system(size: 10, design: .monospaced)), at: CGPoint(x: barX + barW + 4, y: barY + barH - 4), anchor: .leading)
    }

    private func drawDropInSection(ctx: GraphicsContext, size: CGSize) {
        let lam = model.deck.lamination
        let cell = model.deck.cell
        let lay = model.result.laydown

        let cx = size.width * 0.46
        let stripY = size.height * 0.25
        let nestTopY = stripY + 20
        let unitW = min(size.width * 0.52, size.height * 0.92) / 145.0
        let rInPx = CGFloat(lam.statorBoreMM * 0.5) * unitW
        let rOutPx = CGFloat(lam.statorODMM * 0.5) * unitW
        let visGapOut = max(2.0, min(22.0, CGFloat(cell.sleeveRadialClearanceMM * 1e3) * 0.042))
        let sleeveInnerL = cx - rOutPx - visGapOut
        let sleeveInnerR = cx + rOutPx + visGapOut
        let sleeveWall: CGFloat = 34
        let sleeveH: CGFloat = 150

        // Electrical steel strip
        ctx.fill(Path(CGRect(x: sleeveInnerL - 70, y: stripY - 4, width: 70 + visGapOut, height: 6)), with: .color(.blue.opacity(0.35)))
        ctx.fill(Path(CGRect(x: cx + rOutPx, y: stripY - 4, width: 70 + visGapOut, height: 6)), with: .color(.blue.opacity(0.35)))
        ctx.draw(Text("Electrical steel strip (0.20 mm)").font(.system(size: 11, design: .monospaced)), at: CGPoint(x: sleeveInnerL - 68, y: stripY - 14), anchor: .leading)

        // Solenoid tab-break pin
        let pinRect = CGRect(x: cx + rOutPx - 5, y: stripY - 52, width: 10, height: 46)
        ctx.fill(Path(pinRect), with: .color(.secondary.opacity(0.35)))
        ctx.stroke(Path(pinRect), with: .color(.primary), lineWidth: 1.2)
        ctx.draw(Text(String(format: "Tab-break pin (%.1f N)", lay.tabShearForceN)).font(.system(size: 11, design: .monospaced)), at: CGPoint(x: pinRect.maxX + 8, y: pinRect.midY), anchor: .leading)

        // Drooping cut lamination (hanging on left tab, drooping 1.42 mm on right)
        var droopPath = Path()
        droopPath.move(to: CGPoint(x: cx - rOutPx, y: stripY - 1))
        droopPath.addLine(to: CGPoint(x: cx - rInPx, y: stripY + 3))
        droopPath.move(to: CGPoint(x: cx + rInPx, y: stripY + 12))
        droopPath.addLine(to: CGPoint(x: cx + rOutPx, y: stripY + 16))
        ctx.stroke(droopPath, with: .color(.blue), lineWidth: 3.0)
        ctx.fill(Path(ellipseIn: CGRect(x: cx - rOutPx - 3, y: stripY - 4, width: 6, height: 6)), with: .color(.orange))
        ctx.draw(Text(String(format: "Single-tab droop: %.2f mm", lay.statorDroopMM)).font(.system(size: 11, weight: .semibold, design: .monospaced)).foregroundColor(.blue), at: CGPoint(x: cx, y: stripY - 16), anchor: .center)

        // Heated stacking sleeve
        let leftSleeve = CGRect(x: sleeveInnerL - sleeveWall, y: nestTopY, width: sleeveWall, height: sleeveH)
        let rightSleeve = CGRect(x: sleeveInnerR, y: nestTopY, width: sleeveWall, height: sleeveH)
        ctx.fill(Path(leftSleeve), with: .color(.secondary.opacity(0.15)))
        ctx.fill(Path(rightSleeve), with: .color(.secondary.opacity(0.15)))
        ctx.stroke(Path(leftSleeve), with: .color(.primary), lineWidth: 1.3)
        ctx.stroke(Path(rightSleeve), with: .color(.primary), lineWidth: 1.3)

        // Growing partial stack seated on lift platform
        let stackTop = nestTopY + 30
        let stackH: CGFloat = 80
        let statorW = rOutPx - rInPx
        ctx.fill(Path(CGRect(x: cx - rOutPx, y: stackTop, width: statorW, height: stackH)), with: .color(.blue.opacity(0.22)))
        ctx.fill(Path(CGRect(x: cx + rInPx, y: stackTop, width: statorW, height: stackH)), with: .color(.blue.opacity(0.22)))
        ctx.stroke(Path(CGRect(x: cx - rOutPx, y: stackTop, width: statorW, height: stackH)), with: .color(.blue), lineWidth: 1.3)
        ctx.stroke(Path(CGRect(x: cx + rInPx, y: stackTop, width: statorW, height: stackH)), with: .color(.blue), lineWidth: 1.3)

        // Lift platform
        let platW = (rOutPx - 4) * 2
        let platRect = CGRect(x: cx - platW * 0.5, y: stackTop + stackH, width: platW, height: 20)
        ctx.fill(Path(platRect), with: .color(.secondary.opacity(0.25)))
        ctx.stroke(Path(platRect), with: .color(.primary), lineWidth: 1.2)

        // Clearance highlight
        let gapColor: Color = cell.sleeveRadialClearanceMM > 0.06 ? .orange : .green
        ctx.fill(Path(CGRect(x: sleeveInnerL, y: nestTopY, width: visGapOut, height: sleeveH - 12)), with: .color(gapColor.opacity(0.25)))
        ctx.fill(Path(CGRect(x: cx + rOutPx, y: nestTopY, width: visGapOut, height: sleeveH - 12)), with: .color(gapColor.opacity(0.25)))

        let rx = rightSleeve.maxX + 16
        ctx.draw(Text(String(format: "Strip → nest gap: %.2f mm", cell.stripToNestGapMM)).font(.system(size: 11, design: .monospaced)), at: CGPoint(x: rx, y: nestTopY + 8), anchor: .leading)
        ctx.draw(Text(String(format: "3-step preheat:   %.0f °C", lay.stripPreheat3StepsC)).font(.system(size: 11, weight: .semibold, design: .monospaced)).foregroundColor(lay.stripPreheat3StepsC > 90 ? .red : .green), at: CGPoint(x: rx, y: nestTopY + 26), anchor: .leading)
        ctx.draw(Text(String(format: "OD → sleeve gap:  %.0f µm/side", lay.odRadialGapUm)).font(.system(size: 11, weight: .semibold, design: .monospaced)).foregroundColor(gapColor), at: CGPoint(x: rx, y: nestTopY + 62), anchor: .leading)
        ctx.draw(Text(String(format: "Sleeve bore Ø%.2f mm", cell.nestSleeveBoreMM(for: lam))).font(.system(size: 10.5, design: .monospaced)).foregroundColor(.secondary), at: CGPoint(x: rx, y: nestTopY + 78), anchor: .leading)
        ctx.draw(Text(String(format: "Lift platform Ø%.2f mm", cell.liftPlatformODMM(for: lam))).font(.system(size: 10.5, design: .monospaced)).foregroundColor(.secondary), at: CGPoint(x: rx, y: nestTopY + 114), anchor: .leading)
    }

    private func thermalColor(_ u: Double) -> Color {
        // Scientific ironbow-like ramp: cool steel blue -> teal -> amber -> hot orange -> pale yellow
        let t = min(1.0, max(0.0, u))
        if t < 0.35 {
            let k = t / 0.35
            return Color(red: 0.14 + 0.10 * k, green: 0.28 + 0.30 * k, blue: 0.58 - 0.12 * k)
        } else if t < 0.70 {
            let k = (t - 0.35) / 0.35
            return Color(red: 0.24 + 0.68 * k, green: 0.58 - 0.06 * k, blue: 0.46 - 0.36 * k)
        } else {
            let k = (t - 0.70) / 0.30
            return Color(red: 0.92 + 0.08 * k, green: 0.52 + 0.42 * k, blue: 0.10 + 0.32 * k)
        }
    }
}
