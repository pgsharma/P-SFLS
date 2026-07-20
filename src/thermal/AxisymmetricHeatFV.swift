import Foundation

public struct PressParameters: Codable, Equatable, Sendable {
    public var platenTempC: Double = 240.0
    public var targetCoreTempC: Double = 220.0
    public var ambientTempC: Double = 25.0
    public var clampPressureMPa: Double = 3.0
    public var holdSeconds: Double = 120.0
    public var coolSeconds: Double = 180.0
    public var kAcrossWPerMK: Double = 2.0
    public var faceContactWPerM2K: Double = 2000.0
    public var heatedSleeve: Bool = true
    public var heatedBorePost: Bool = true
    public var tabDwellS: Double = 0.08

    public init() {}
}

public struct ThermalCurveSample: Codable, Sendable {
    public var timeS: Double
    public var minTempC: Double
    public var avgTempC: Double
}

public struct ThermalFieldFrame: Sendable {
    public var progress: Double
    public var timeS: Double
    public var nr: Int
    public var nz: Int
    public var tempsC: [Double]   // row-major [i * nz + j]
    public var minTempC: Double
    public var maxTempC: Double
}

public struct ThermalSolveResult: Sendable {
    public var heatUpS: Double
    public var tightFit20umRefS: Double
    public var facesOnlyRefS: Double
    public var totalPressS: Double
    public var statorForceKN: Double
    public var totalForceKN: Double
    public var outerConductanceWPerM2K: Double
    public var innerConductanceWPerM2K: Double
    public var curve: [ThermalCurveSample]
    public var frames: [ThermalFieldFrame]
}

public enum AxisymmetricHeatFV {
    public static let rhoSteel = 7650.0
    public static let cpSteel = 480.0
    public static let kPlaneSteel = 28.0
    public static let fillFactor = 0.95
    public static let kAir = 0.03

    public static func solve(
        lam: LaminationSpec,
        cell: CellGeometry,
        press: PressParameters,
        nr: Int = 18,
        nz: Int = 22
    ) -> ThermalSolveResult {
        let gapOut = max(10e-6, cell.sleeveRadialClearanceM)
        let gapIn = max(10e-6, cell.postRadialClearanceM)
        let hOut = press.heatedSleeve ? (kAir / gapOut) : 0.0
        let hIn = press.heatedBorePost ? (0.5 * kAir / gapIn) : 0.0

        let main = integrateFV(lam: lam, press: press, hIn: hIn, hOut: hOut, nr: nr, nz: nz, record: true)

        // Compute tight-fit (20 um) and faces-only reference curves for engineering comparison
        let h20 = kAir / 20e-6
        let tight = integrateFV(lam: lam, press: press, hIn: 0.5 * h20, hOut: h20, nr: 14, nz: 18, record: false)
        let faces = integrateFV(lam: lam, press: press, hIn: 0.0, hOut: 0.0, nr: 14, nz: 18, record: false)

        let statorForceKN = press.clampPressureMPa * lam.statorRingAreaMM2 * 1e-3
        let totalForceKN = press.clampPressureMPa * lam.totalRingAreaMM2 * 1e-3

        return ThermalSolveResult(
            heatUpS: main.timeToTargetS,
            tightFit20umRefS: tight.timeToTargetS,
            facesOnlyRefS: faces.timeToTargetS,
            totalPressS: main.timeToTargetS + press.holdSeconds,
            statorForceKN: statorForceKN,
            totalForceKN: totalForceKN,
            outerConductanceWPerM2K: hOut,
            innerConductanceWPerM2K: hIn,
            curve: main.curve,
            frames: main.frames
        )
    }

    public struct FVRun: Sendable {
        public var timeToTargetS: Double
        public var curve: [ThermalCurveSample]
        public var frames: [ThermalFieldFrame]
    }

    /// Cell-centered finite-volume integrator on hollow cylinder [r0, r1] x [0, H].
    public static func integrateFV(
        lam: LaminationSpec,
        press: PressParameters,
        hIn: Double,
        hOut: Double,
        nr: Int,
        nz: Int,
        record: Bool
    ) -> FVRun {
        let r0 = lam.statorInnerRadiusM
        let r1 = lam.statorOuterRadiusM
        let H = lam.stackHeightM
        let dr = (r1 - r0) / Double(nr)
        let dz = H / Double(nz)

        let kr = kPlaneSteel * fillFactor
        let kz = max(0.1, press.kAcrossWPerMK)
        let cap = rhoSteel * cpSteel * fillFactor
        let dt = 0.2 * min(dr * dr * cap / kr, dz * dz * cap / kz)

        let tHot = press.platenTempC
        let target = min(press.targetCoreTempC, tHot - 0.5)
        let tInit = press.ambientTempC

        var rCell = [Double](repeating: 0, count: nr)
        var rFace = [Double](repeating: 0, count: nr + 1)
        for i in 0..<nr { rCell[i] = r0 + (Double(i) + 0.5) * dr }
        for i in 0...nr { rFace[i] = r0 + Double(i) * dr }

        let uFace = 1.0 / (1.0 / max(1.0, press.faceContactWPerM2K) + dz / (2.0 * kz))
        let total = nr * nz
        var T = [Double](repeating: tInit, count: total)
        var nextT = [Double](repeating: tInit, count: total)

        var curve: [ThermalCurveSample] = []
        var rawFrames: [(Double, [Double], Double, Double)] = []
        if record {
            curve.append(ThermalCurveSample(timeS: 0, minTempC: tInit, avgTempC: tInit))
            rawFrames.append((0, T, tInit, tInit))
        }

        let invCap = dt / cap
        let invDr = 1.0 / dr
        let invDz = 1.0 / dz
        let invDr2 = invDr * invDr
        let invDz2 = invDz * invDz

        var t = 0.0
        let maxTime = 2400.0
        var nextSampleT = 2.0

        while t < maxTime {
            var minT = Double.infinity
            var maxT = -Double.infinity
            var sumT = 0.0

            for i in 0..<nr {
                let row = i * nz
                let invRc = 1.0 / rCell[i]
                let rfL = rFace[i]
                let rfR = rFace[i + 1]

                for j in 0..<nz {
                    let idx = row + j
                    let tc = T[idx]
                    var q = 0.0

                    if i == 0 {
                        q += hIn * (tHot - tc) * rfL * invRc * invDr
                    } else {
                        q += kr * (T[idx - nz] - tc) * rfL * invRc * invDr2
                    }
                    if i == nr - 1 {
                        q += hOut * (tHot - tc) * rfR * invRc * invDr
                    } else {
                        q += kr * (T[idx + nz] - tc) * rfR * invRc * invDr2
                    }

                    if j == 0 {
                        q += uFace * (tHot - tc) * invDz
                    } else {
                        q += kz * (T[idx - 1] - tc) * invDz2
                    }
                    if j == nz - 1 {
                        q += uFace * (tHot - tc) * invDz
                    } else {
                        q += kz * (T[idx + 1] - tc) * invDz2
                    }

                    let tn = tc + q * invCap
                    nextT[idx] = tn
                    if tn < minT { minT = tn }
                    if tn > maxT { maxT = tn }
                    sumT += tn
                }
            }

            swap(&T, &nextT)
            t += dt

            if record && t >= nextSampleT {
                curve.append(ThermalCurveSample(timeS: t, minTempC: minT, avgTempC: sumT / Double(total)))
                if rawFrames.count < 48 && (rawFrames.isEmpty || t - rawFrames.last!.0 >= 10.0) {
                    rawFrames.append((t, T, minT, maxT))
                }
                nextSampleT += 2.0
            }

            if minT >= target {
                if record {
                    curve.append(ThermalCurveSample(timeS: t, minTempC: minT, avgTempC: sumT / Double(total)))
                    rawFrames.append((t, T, minT, maxT))
                }
                break
            }
        }

        var frames: [ThermalFieldFrame] = []
        if record && !rawFrames.isEmpty {
            let denom = max(1e-6, t)
            let want = min(12, rawFrames.count)
            for k in 0..<want {
                let idx = want == 1 ? 0 : Int(round(Double(k) * Double(rawFrames.count - 1) / Double(want - 1)))
                let f = rawFrames[idx]
                frames.append(ThermalFieldFrame(
                    progress: min(1.0, f.0 / denom),
                    timeS: f.0,
                    nr: nr,
                    nz: nz,
                    tempsC: f.1,
                    minTempC: f.2,
                    maxTempC: f.3
                ))
            }
        }

        return FVRun(timeToTargetS: t, curve: curve, frames: frames)
    }
}
