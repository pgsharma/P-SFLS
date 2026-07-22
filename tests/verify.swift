import Foundation

private var nPass = 0
private var nFail = 0

func check(_ cond: Bool, _ label: String, file: String = #file, line: Int = #line) {
    if cond {
        nPass += 1
    } else {
        nFail += 1
        fputs("FAIL [\(URL(fileURLWithPath: file).lastPathComponent):\(line)] \(label)\n", stderr)
    }
}

func checkClose(_ actual: Double, _ expected: Double, tol: Double, _ label: String, file: String = #file, line: Int = #line) {
    check(abs(actual - expected) <= tol, "\(label): actual=\(actual), expected=\(expected) ± \(tol)", file: file, line: line)
}

func verifyGeometry() {
    let lam = LaminationSpec()
    let cell = CellGeometry()

    checkClose(cell.nestSleeveBoreMM(for: lam), 112.0, tol: 1e-9, "Heated sleeve bore = 112.0 mm")
    checkClose(cell.pressPostODMM(for: lam), 68.0, tol: 1e-9, "Press bore post = 68.0 mm")
    checkClose(cell.liftPlatformODMM(for: lam), 110.0, tol: 1e-9, "Lift platform = 110.0 mm")
    checkClose(cell.stripToNestGapMM, 0.5, tol: 1e-9, "Strip-to-nest vertical gap = 0.5 mm")

    let loaded = ContourSet.loadDefault()
    check(loaded.sourcePath != nil, "24s20p contour dataset loaded from data/stator_24s20p.json")
    checkClose(loaded.set.perimeterMM(for: .statorOut), .pi * lam.statorODMM, tol: 0.5, "Stator OD perimeter matches pi*D")
    checkClose(loaded.set.perimeterMM(for: .statorIn), 1287.5, tol: 10.0, "24-slot stator inner perimeter")
    checkClose(loaded.set.totalCutLengthMM, 2015.6, tol: 15.0, "Total 4-contour cut length")
}

func verifyKinematics() {
    // Analytical check 1: closed 2-point back-and-forth segment of length L = 0.1 m (100 mm)
    // With feed = 0.5 m/s, acc = 10 m/s^2 -> each leg is trapezoidal: T_leg = L/v + v/a = 0.2 + 0.05 = 0.25 s -> total 0.50 s
    let backForth = [Vec2(0, 0), Vec2(100, 0)]
    let bfTraj = TrajectoryPlanner.planClosedContour(
        contour: .statorOut,
        pointsMM: backForth,
        feedMPerS: 0.5,
        accelMPerS2: 10.0,
        cornerTolM: 20e-6
    )
    checkClose(bfTraj.pathLengthM, 0.2, tol: 1e-9, "Analytical 2-leg path length = 0.2 m")
    // Note: 180-deg reversal at midpoint forces vc[1] = 0 -> two independent rest-to-rest legs of 0.25 s each
    checkClose(bfTraj.durationS, 0.50, tol: 1e-4, "Analytical trapezoidal rest-to-rest duration = 0.50 s")

    // Analytical check 2: 90-degree square corner speed cap
    let square = [Vec2(0, 0), Vec2(100, 0), Vec2(100, 100), Vec2(0, 100)]
    let acc = 20.0
    let tol = 20e-6
    let sqTraj = TrajectoryPlanner.planClosedContour(
        contour: .statorOut,
        pointsMM: square,
        feedMPerS: 2.0,
        accelMPerS2: acc,
        cornerTolM: tol
    )
    let s45 = sin(.pi / 4.0)
    let expectedV90 = sqrt(acc * tol * s45 / (1.0 - s45))
    checkClose(sqTraj.cornerSpeedsMPerS[1], expectedV90, tol: 1e-6, "Analytical 90-deg corner speed cap")

    // Real 24-slot stator contour check
    let loaded = ContourSet.loadDefault()
    let statorTraj = TrajectoryPlanner.planClosedContour(
        contour: .statorIn,
        pointsMM: loaded.set.pointsMM(for: .statorIn),
        feedMPerS: 40.0 / 60.0,
        accelMPerS2: 2.0 * 9.81
    )
    check(statorTraj.durationS > 2.0 && statorTraj.durationS < 8.0, "Real stator slot cut duration realistic: \(statorTraj.durationS) s")
    check((statorTraj.speedMPerS.max() ?? 0.0) <= 40.0 / 60.0 + 1e-6, "Planned speed obeys feed cap")
}

func verifyDynamics() {
    var p = StageParameters()
    p.stageMassKg = 1.0
    p.beltStiffnessKNPerMM = 1.0   // 1e6 N/m -> f_n = sqrt(1e6 / 1) / (2*pi) = 159.1549 Hz
    checkClose(p.beltNaturalHz, 1000.0 / (2.0 * .pi), tol: 1e-6, "Analytical belt natural frequency f_n")

    // Real stator inner contour under baseline parameters
    let loaded = ContourSet.loadDefault()
    var pCad = StageParameters()
    let traj = TrajectoryPlanner.planClosedContour(
        contour: .statorIn,
        pointsMM: loaded.set.pointsMM(for: .statorIn),
        feedMPerS: pCad.feedMPerS,
        accelMPerS2: pCad.accelMPerS2
    )
    pCad.inputShaping = false
    let resPlain = BeltStageODE.integrate(trajectory: traj, params: pCad)
    pCad.inputShaping = true
    let resShaped = BeltStageODE.integrate(trajectory: traj, params: pCad)

    check(resPlain.maxOffPathUm > 0.5 && resPlain.maxOffPathUm < 250.0, "Plain off-path error bounded: \(resPlain.maxOffPathUm) um")
    check(resShaped.maxOffPathUm <= resPlain.maxOffPathUm + 5.0, "ZV shaping maintains tight contour error")
    check(resShaped.rmsForceN < resShaped.continuousLimitN, "RMS motor force within continuous rating")
    check(resShaped.trace.count > 100, "Dynamics trace populated")
}

func verifyLaydownMechanics() {
    let lam = LaminationSpec()
    let cell = CellGeometry()
    let lay = LaydownMechanics.evaluate(lam: lam, cell: cell, nestTempC: 240.0, ambientTempC: 25.0, sheetStepS: 8.5)

    checkClose(lay.statorSheetMassG, 4.77, tol: 0.05, "Stator lamination mass = 4.77 g")
    checkClose(lay.statorDroopMM, 1.42, tol: 0.10, "Single-tab cantilever droop = 1.42 mm")
    checkClose(lay.tabShearForceN, 48.6, tol: 0.5, "Three 0.3 mm tabs shear force = 48.6 N")
    checkClose(lay.settle20umMs, 54.0, tol: 2.0, "Air squeeze-film settling to 20 um = 54 ms")
    checkClose(lay.settle10umMs / lay.settle20umMs, 4.0, tol: 1e-6, "Squeeze-film scales exactly as 1/h^2")
    check(lay.stripPreheat3StepsC > 120.0, "Strip preheat over 240 C nest flags premature coat cure")
}

func verifyThermalFV() {
    let lam = LaminationSpec()

    // 1. Analytical 1D Fourier slab diffusion benchmark (insulated radial sides, Dirichlet faces h_face = 1e9)
    var pSlab = PressParameters()
    pSlab.platenTempC = 240.0
    pSlab.ambientTempC = 25.0
    pSlab.targetCoreTempC = 220.0
    pSlab.kAcrossWPerMK = 2.0
    pSlab.faceContactWPerM2K = 1.0e9
    let slabRun = AxisymmetricHeatFV.integrateFV(lam: lam, press: pSlab, hIn: 0.0, hOut: 0.0, nr: 4, nz: 32, record: false)

    // Exact 1D Fourier series at midplane z = H/2: find t where theta(t) = (240 - 220) / (240 - 25) = 20 / 215
    let alphaZ = pSlab.kAcrossWPerMK / (AxisymmetricHeatFV.rhoSteel * AxisymmetricHeatFV.cpSteel * AxisymmetricHeatFV.fillFactor)
    let H = lam.stackHeightM
    let targetTheta = (240.0 - 220.0) / (240.0 - 25.0)
    func slabTheta(_ t: Double) -> Double {
        var s = 0.0
        for m in 0..<25 {
            let k = Double(2 * m + 1)
            let sign = (m % 2 == 0) ? 1.0 : -1.0
            let lamK = k * .pi / H
            s += (sign / k) * exp(-lamK * lamK * alphaZ * t)
        }
        return (4.0 / .pi) * s
    }
    var lo = 1.0, hi = 2000.0
    for _ in 0..<60 {
        let mid = 0.5 * (lo + hi)
        if slabTheta(mid) > targetTheta { lo = mid } else { hi = mid }
    }
    let exactSlabS = 0.5 * (lo + hi)
    let relErr = abs(slabRun.timeToTargetS - exactSlabS) / exactSlabS
    check(relErr < 0.01, "1D Fourier slab benchmark error < 1% (FV=\(String(format: "%.2f", slabRun.timeToTargetS))s, exact=\(String(format: "%.2f", exactSlabS))s)")

    // 2. Grid refinement convergence check (12x16 vs 22x30 on tight-fit 20 um case)
    let pPress = PressParameters()
    let h20 = AxisymmetricHeatFV.kAir / 20e-6
    let coarse = AxisymmetricHeatFV.integrateFV(lam: lam, press: pPress, hIn: 0.5 * h20, hOut: h20, nr: 12, nz: 16, record: false)
    let fine = AxisymmetricHeatFV.integrateFV(lam: lam, press: pPress, hIn: 0.5 * h20, hOut: h20, nr: 22, nz: 30, record: false)
    let gridDiff = abs(coarse.timeToTargetS - fine.timeToTargetS) / fine.timeToTargetS
    check(gridDiff < 0.025, "2D FV grid-refinement convergence < 2.5% (coarse=\(String(format: "%.1f", coarse.timeToTargetS))s, fine=\(String(format: "%.1f", fine.timeToTargetS))s)")

    // 3. Loose-sleeve (450/430 um) vs 20 um tight-fit regression
    let cell = CellGeometry()
    let res = AxisymmetricHeatFV.solve(lam: lam, cell: cell, press: pPress)
    check(res.tightFit20umRefS > 70.0 && res.tightFit20umRefS < 95.0, "20 um tight-fit heat-up ~81 s: \(res.tightFit20umRefS) s")
    check(res.facesOnlyRefS > 420.0 && res.facesOnlyRefS < 500.0, "Faces-only heat-up ~457 s: \(res.facesOnlyRefS) s")
    check(res.heatUpS > res.tightFit20umRefS * 2.5, "450/430 um CAD air gap slows heat-up >2.5x: \(res.heatUpS) s vs \(res.tightFit20umRefS) s")
    checkClose(res.statorForceKN, 9.35, tol: 0.1, "3 MPa stator clamping force = 9.35 kN")
    check(!res.frames.isEmpty, "2D thermal field frames recorded")
}

func verifyDecksAndDriver() {
    let loaded = ContourSet.loadDefault()
    for path in ["examples/stator_24s20p_loose.json", "examples/stator_24s20p_tight.json", "examples/stator_24s20p_highspeed.json"] {
        let deck = try? ProblemDeck.load(from: URL(fileURLWithPath: path))
        check(deck != nil, "Example deck loads cleanly: \(path)")
        if let deck {
            let res = SolverDriver.solve(deck: deck, contours: loaded.set)
            check(res.summary.solveTimeMs < 500.0, "Full solve < 500 ms for \(deck.name) (\(String(format: "%.1f", res.summary.solveTimeMs)) ms)")
            check(res.playback.count > 400, "Playback timeline populated for \(deck.name)")
        }
    }
}

@main
enum VerifySuite {
    static func main() {
        verifyGeometry()
        verifyKinematics()
        verifyDynamics()
        verifyLaydownMechanics()
        verifyThermalFV()
        verifyDecksAndDriver()

        if nFail > 0 {
            fputs("\nVerification FAILED: \(nFail) failed, \(nPass) passed.\n", stderr)
            exit(1)
        }
        print("Verification PASSED: \(nPass) checks.")
    }
}
