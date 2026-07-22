import Foundation

public struct SolveSummary: Codable, Sendable {
    public var deckName: String
    public var solveTimeMs: Double
    public var totalCutLengthMM: Double
    public var laserCutPerSheetS: Double
    public var totalPerSheetS: Double
    public var stackingMinutes: Double
    public var heatUpS: Double
    public var tightFit20umRefS: Double
    public var facesOnlyRefS: Double
    public var totalPressS: Double
    public var totalCycleMinutes: Double
    public var maxOffPathUm: Double
    public var rmsForceN: Double
    public var peakForceN: Double
    public var continuousForceLimitN: Double
    public var beltRingingHz: Double
    public var statorPressForceKN: Double
    public var totalPressForceKN: Double
    public var odRadialGapUm: Double
    public var boreRadialGapUm: Double
    public var singleTabDroopMM: Double
    public var tabShearForceN: Double
    public var stripPreheat3StepsC: Double
}

public struct SolveResult: Sendable {
    public var deck: ProblemDeck
    public var contours: ContourSet
    public var trajectories: [ContourTrajectory]
    public var playback: [TrajectorySample]
    public var dynamics: StageDynamicsResult
    public var laydown: LaydownResult
    public var thermal: ThermalSolveResult
    public var summary: SolveSummary
}

public enum SolverDriver {
    public static func solve(deck: ProblemDeck, contours: ContourSet) -> SolveResult {
        let t0 = DispatchTime.now().uptimeNanoseconds

        let feed = deck.stage.feedMPerS
        let acc = deck.stage.accelMPerS2
        let tol = deck.stage.cornerTolUm * 1e-6

        let trajectories = ContourID.allCases.map { id in
            TrajectoryPlanner.planClosedContour(
                contour: id,
                pointsMM: contours.pointsMM(for: id),
                feedMPerS: feed,
                accelMPerS2: acc,
                cornerTolM: tol
            )
        }

        let statorTraj = trajectories.first { $0.contour == .statorIn } ?? trajectories[0]
        let dynamics = BeltStageODE.integrate(trajectory: statorTraj, params: deck.stage)
        let playback = TrajectoryPlanner.buildTimeline(trajectories: trajectories)

        let cutPerSheet = trajectories.reduce(0.0) { $0 + $1.durationS }
        let overheadPerSheet = 0.65 + 3.0 * Double(deck.cell.tabCount) * deck.press.tabDwellS
        let totalPerSheet = cutPerSheet + overheadPerSheet
        let stackingMin = (totalPerSheet * Double(deck.lamination.sheetCount)) / 60.0

        let laydown = LaydownMechanics.evaluate(
            lam: deck.lamination,
            cell: deck.cell,
            nestTempC: deck.press.platenTempC,
            ambientTempC: deck.press.ambientTempC,
            sheetStepS: totalPerSheet
        )
        let thermal = AxisymmetricHeatFV.solve(
            lam: deck.lamination,
            cell: deck.cell,
            press: deck.press
        )

        let totalCycleMin = stackingMin + (thermal.totalPressS + deck.press.coolSeconds + 18.0) / 60.0
        let solveMs = Double(DispatchTime.now().uptimeNanoseconds - t0) / 1e6

        let summary = SolveSummary(
            deckName: deck.name,
            solveTimeMs: solveMs,
            totalCutLengthMM: contours.totalCutLengthMM,
            laserCutPerSheetS: cutPerSheet,
            totalPerSheetS: totalPerSheet,
            stackingMinutes: stackingMin,
            heatUpS: thermal.heatUpS,
            tightFit20umRefS: thermal.tightFit20umRefS,
            facesOnlyRefS: thermal.facesOnlyRefS,
            totalPressS: thermal.totalPressS,
            totalCycleMinutes: totalCycleMin,
            maxOffPathUm: dynamics.maxOffPathUm,
            rmsForceN: dynamics.rmsForceN,
            peakForceN: dynamics.peakForceN,
            continuousForceLimitN: dynamics.continuousLimitN,
            beltRingingHz: dynamics.beltRingingHz,
            statorPressForceKN: thermal.statorForceKN,
            totalPressForceKN: thermal.totalForceKN,
            odRadialGapUm: laydown.odRadialGapUm,
            boreRadialGapUm: laydown.boreRadialGapUm,
            singleTabDroopMM: laydown.statorDroopMM,
            tabShearForceN: laydown.tabShearForceN,
            stripPreheat3StepsC: laydown.stripPreheat3StepsC
        )

        return SolveResult(
            deck: deck,
            contours: contours,
            trajectories: trajectories,
            playback: playback,
            dynamics: dynamics,
            laydown: laydown,
            thermal: thermal,
            summary: summary
        )
    }

    public static func exportResults(_ result: SolveResult, to directory: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        try enc.encode(result.summary).write(to: directory.appendingPathComponent("summary.json"), options: .atomic)

        var dynLines = ["time_s,force_N,off_path_um,speed_m_per_min"]
        dynLines.reserveCapacity(result.dynamics.trace.count + 1)
        for s in result.dynamics.trace {
            dynLines.append(String(format: "%.6f,%.3f,%.3f,%.3f", s.timeS, s.forceN, s.offPathUm, s.speedMPerMin))
        }
        try dynLines.joined(separator: "\n").write(to: directory.appendingPathComponent("dynamics.csv"), atomically: true, encoding: .utf8)

        var thLines = ["time_s,min_temp_C,avg_temp_C"]
        thLines.reserveCapacity(result.thermal.curve.count + 1)
        for p in result.thermal.curve {
            thLines.append(String(format: "%.3f,%.3f,%.3f", p.timeS, p.minTempC, p.avgTempC))
        }
        try thLines.joined(separator: "\n").write(to: directory.appendingPathComponent("thermal.csv"), atomically: true, encoding: .utf8)
    }
}
