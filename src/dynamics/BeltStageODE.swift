import Foundation

public struct StageParameters: Codable, Equatable, Sendable {
    public var feedMPerMin: Double = 40.0
    public var accelG: Double = 2.0
    public var stageMassKg: Double = 1.5
    public var beltStiffnessKNPerMM: Double = 1.5
    public var loopHz: Double = 120.0
    public var inputShaping: Bool = true
    public var massErrorFraction: Double = 0.05
    public var freqErrorFraction: Double = 0.10
    public var cornerTolUm: Double = 20.0

    // M-class gearless motor on 20T HTD-5M pulley (two motors per axis)
    public var motorPeakTorqueNm: Double = 4.39
    public var motorContinuousTorqueNm: Double = 1.69
    public var motorInertiaKgM2: Double = 9.31e-5
    public var pulleyPitchDiameterMM: Double = 31.83
    public var drivesPerAxis: Int = 2

    public init() {}

    public var feedMPerS: Double { feedMPerMin / 60.0 }
    public var accelMPerS2: Double { accelG * 9.81 }
    public var pulleyRadiusM: Double { pulleyPitchDiameterMM * 0.5e-3 }
    public var beltStiffnessNPerM: Double { beltStiffnessKNPerMM * 1e6 }

    public var reflectedMotorMassKg: Double {
        let r = pulleyRadiusM
        return Double(drivesPerAxis) * motorInertiaKgM2 / (r * r)
    }
    public var peakForceN: Double { Double(drivesPerAxis) * motorPeakTorqueNm / pulleyRadiusM }
    public var continuousForceN: Double { Double(drivesPerAxis) * motorContinuousTorqueNm / pulleyRadiusM }
    public var beltNaturalHz: Double { sqrt(beltStiffnessNPerM / max(0.05, stageMassKg)) / (2.0 * .pi) }
}

public struct DynamicsSample: Sendable {
    public var timeS: Double
    public var forceN: Double
    public var offPathUm: Double
    public var speedMPerMin: Double
}

public struct StageDynamicsResult: Sendable {
    public var outlineDurationS: Double
    public var maxOffPathUm: Double
    public var rmsForceN: Double
    public var peakForceN: Double
    public var continuousLimitN: Double
    public var peakLimitN: Double
    public var beltRingingHz: Double
    public var effectiveLoopHz: Double
    public var reflectedMotorMassKg: Double
    public var laserPowerRequiredW: Double
    public var laserPowerLimitW: Double
    public var trace: [DynamicsSample]

    public var withinContourSpec: Bool { maxOffPathUm <= 20.0 }
    public var withinForceSpec: Bool { rmsForceN <= continuousLimitN && peakForceN <= peakLimitN }
}

public enum BeltStageODE {
    public static let defaultControlPeriodS: Double = 250.0e-6  // 4 kHz discrete servo
    public static let beltDampingRatio: Double = 0.03

    public static func integrate(
        trajectory: ContourTrajectory,
        params: StageParameters,
        controlPeriodS: Double = defaultControlPeriodS,
        traceCount: Int = 240
    ) -> StageDynamicsResult {
        let n = trajectory.xM.count
        guard n >= 4 else {
            return StageDynamicsResult(
                outlineDurationS: 0, maxOffPathUm: 0, rmsForceN: 0, peakForceN: 0,
                continuousLimitN: params.continuousForceN, peakLimitN: params.peakForceN,
                beltRingingHz: params.beltNaturalHz, effectiveLoopHz: min(params.loopHz, params.beltNaturalHz / 3.0),
                reflectedMotorMassKg: params.reflectedMotorMassKg,
                laserPowerRequiredW: params.feedMPerMin * 10.0, laserPowerLimitW: 500.0,
                trace: []
            )
        }

        let dt = trajectory.dtS
        let kBelt = max(1e5, params.beltStiffnessNPerM)
        let mStage = max(0.05, params.stageMassKg)
        let mMot = params.reflectedMotorMassKg
        let fPeak = params.peakForceN
        let fCont = params.continuousForceN

        let fRing = sqrt(kBelt / mStage) / (2.0 * .pi)
        let effHz = min(params.loopHz, fRing / 3.0)
        let kStep = max(1, Int(controlPeriodS / dt))

        var refX = boxcar(trajectory.xM, width: kStep)
        var refY = boxcar(trajectory.yM, width: kStep)

        if params.inputShaping {
            let fAssumed = max(10.0, fRing * (1.0 - params.freqErrorFraction))
            let lag = max(1, Int(round(0.5 / fAssumed / dt)))
            var sx = [Double](repeating: 0, count: n)
            var sy = [Double](repeating: 0, count: n)
            for i in 0..<n {
                let j = max(0, i - lag)
                sx[i] = 0.5 * (refX[i] + refX[j])
                sy[i] = 0.5 * (refY[i] + refY[j])
            }
            refX = sx
            refY = sy
        }

        let velX = centralDiff(refX, dt: dt)
        let velY = centralDiff(refY, dt: dt)
        let accX = centralDiff(velX, dt: dt)
        let accY = centralDiff(velY, dt: dt)

        let mEst = (mMot + mStage) * (1.0 + params.massErrorFraction)
        let omega = 2.0 * .pi * effHz
        let kp = mEst * omega * omega
        let kd = 2.0 * mEst * omega
        let cBelt = 2.0 * beltDampingRatio * sqrt(kBelt * mStage)

        var xmX = refX[0], xmY = refY[0]
        var vmX = 0.0, vmY = 0.0
        var xsX = refX[0], xsY = refY[0]
        var vsX = 0.0, vsY = 0.0
        var xqX = xmX, xqY = xmY
        var vqX = 0.0, vqY = 0.0
        var fx = 0.0, fy = 0.0

        var outX = [Double](repeating: 0, count: n)
        var outY = [Double](repeating: 0, count: n)
        var forceAxis = [Double](repeating: 0, count: n)

        var forceSqSum = 0.0
        var peakF = 0.0

        for i in 0..<n {
            if i % kStep == 0 {
                if i > 0 {
                    let j = max(0, i - kStep)
                    let ux = mEst * accX[i] + kp * (refX[j] - xqX) + kd * (velX[j] - vqX)
                    let uy = mEst * accY[i] + kp * (refY[j] - xqY) + kd * (velY[j] - vqY)
                    fx = min(fPeak, max(-fPeak, ux))
                    fy = min(fPeak, max(-fPeak, uy))
                } else {
                    fx = 0.0
                    fy = 0.0
                }
                xqX = xmX; xqY = xmY
                vqX = vmX; vqY = vmY
            }

            let fbX = kBelt * (xmX - xsX) + cBelt * (vmX - vsX)
            let fbY = kBelt * (xmY - xsY) + cBelt * (vmY - vsY)

            // Symplectic Euler update for coupled two-mass spring-damper
            vmX += (fx - fbX) / mMot * dt
            vmY += (fy - fbY) / mMot * dt
            xmX += vmX * dt
            xmY += vmY * dt

            vsX += fbX / mStage * dt
            vsY += fbY / mStage * dt
            xsX += vsX * dt
            xsY += vsY * dt

            outX[i] = xsX
            outY[i] = xsY

            let f = max(abs(fx), abs(fy))
            forceAxis[i] = f
            if f > peakF { peakF = f }
            forceSqSum += f * f
        }

        let checkStride = max(1, min(20, n / 400))
        let window = 600
        var worstErrM = 0.0
        for i in stride(from: 0, to: n, by: checkStride) {
            let d = perpendicularDistance(px: outX[i], py: outY[i], pathX: trajectory.xM, pathY: trajectory.yM, center: i, window: window)
            if d > worstErrM { worstErrM = d }
        }

        let traceStride = max(1, n / max(24, traceCount))
        var trace: [DynamicsSample] = []
        trace.reserveCapacity(traceCount + 2)
        for i in stride(from: 0, to: n, by: traceStride) {
            let d = perpendicularDistance(px: outX[i], py: outY[i], pathX: trajectory.xM, pathY: trajectory.yM, center: i, window: window)
            if d > worstErrM { worstErrM = d }
            trace.append(DynamicsSample(
                timeS: Double(i) * dt,
                forceN: forceAxis[i],
                offPathUm: d * 1e6,
                speedMPerMin: trajectory.speedMPerS[i] * 60.0
            ))
        }

        return StageDynamicsResult(
            outlineDurationS: trajectory.durationS,
            maxOffPathUm: worstErrM * 1e6,
            rmsForceN: sqrt(forceSqSum / Double(n)),
            peakForceN: peakF,
            continuousLimitN: fCont,
            peakLimitN: fPeak,
            beltRingingHz: fRing,
            effectiveLoopHz: effHz,
            reflectedMotorMassKg: mMot,
            laserPowerRequiredW: params.feedMPerMin * 10.0,
            laserPowerLimitW: 500.0,
            trace: trace
        )
    }

    private static func perpendicularDistance(
        px: Double, py: Double,
        pathX: [Double], pathY: [Double],
        center: Int, window: Int
    ) -> Double {
        let lo = max(0, center - window)
        let hi = min(pathX.count - 2, center + window)
        var bestSq = Double.infinity
        for j in lo...hi {
            let ax = pathX[j], ay = pathY[j]
            let dx = pathX[j + 1] - ax
            let dy = pathY[j + 1] - ay
            let l2 = dx * dx + dy * dy
            let u = l2 > 1e-18 ? min(1.0, max(0.0, ((px - ax) * dx + (py - ay) * dy) / l2)) : 0.0
            let ex = ax + u * dx - px
            let ey = ay + u * dy - py
            let d2 = ex * ex + ey * ey
            if d2 < bestSq { bestSq = d2 }
        }
        return sqrt(bestSq)
    }

    private static func boxcar(_ a: [Double], width: Int) -> [Double] {
        guard width > 1, !a.isEmpty else { return a }
        let n = a.count
        let half = width / 2
        var out = [Double](repeating: 0, count: n)
        var sum = 0.0
        for k in 0..<width { sum += a[min(n - 1, max(0, k - half))] }
        let invW = 1.0 / Double(width)
        out[0] = sum * invW
        for i in 1..<n {
            sum += a[min(n - 1, max(0, i - 1 - half + width))] - a[min(n - 1, max(0, i - 1 - half))]
            out[i] = sum * invW
        }
        return out
    }

    private static func centralDiff(_ a: [Double], dt: Double) -> [Double] {
        let n = a.count
        guard n >= 2 else { return [Double](repeating: 0, count: n) }
        var out = [Double](repeating: 0, count: n)
        out[0] = (a[1] - a[0]) / dt
        let inv2 = 0.5 / dt
        for i in 1..<(n - 1) { out[i] = (a[i + 1] - a[i - 1]) * inv2 }
        out[n - 1] = (a[n - 1] - a[n - 2]) / dt
        return out
    }
}
