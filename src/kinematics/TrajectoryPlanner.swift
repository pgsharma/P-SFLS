import Foundation

public struct TrajectorySample: Sendable {
    public var timeS: Double
    public var xM: Double
    public var yM: Double
    public var speedMPerS: Double
    public var laserOn: Bool
    public var contour: ContourID

    public init(timeS: Double, xM: Double, yM: Double, speedMPerS: Double, laserOn: Bool, contour: ContourID) {
        self.timeS = timeS
        self.xM = xM
        self.yM = yM
        self.speedMPerS = speedMPerS
        self.laserOn = laserOn
        self.contour = contour
    }
}

public struct ContourTrajectory: Sendable {
    public var contour: ContourID
    public var dtS: Double
    public var durationS: Double
    public var pathLengthM: Double
    public var xM: [Double]
    public var yM: [Double]
    public var speedMPerS: [Double]
    public var cornerSpeedsMPerS: [Double]
}

public enum TrajectoryPlanner {
    public static let defaultCornerTolM: Double = 20.0e-6   // 20 µm chordal corner deviation
    public static let defaultDTS: Double = 50.0e-6          // 20 kHz kinematic sampling

    /// Plans a closed planar contour in SI units (meters, m/s, m/s^2) using chordal corner speed
    /// limiting followed by forward/backward kinematic acceleration passes.
    public static func planClosedContour(
        contour: ContourID,
        pointsMM: [Vec2],
        feedMPerS: Double,
        accelMPerS2: Double,
        cornerTolM: Double = defaultCornerTolM,
        dtS: Double = defaultDTS
    ) -> ContourTrajectory {
        guard pointsMM.count >= 2 else {
            return ContourTrajectory(contour: contour, dtS: dtS, durationS: 0, pathLengthM: 0, xM: [], yM: [], speedMPerS: [], cornerSpeedsMPerS: [])
        }

        let feed = max(1e-3, feedMPerS)
        let acc = max(1e-2, accelMPerS2)
        let tol = max(1e-8, cornerTolM)

        var px: [Double] = [pointsMM[0].x * 1e-3]
        var py: [Double] = [pointsMM[0].y * 1e-3]
        var ux: [Double] = []
        var uy: [Double] = []
        var segL: [Double] = []
        px.reserveCapacity(pointsMM.count + 1)
        py.reserveCapacity(pointsMM.count + 1)
        ux.reserveCapacity(pointsMM.count)
        uy.reserveCapacity(pointsMM.count)
        segL.reserveCapacity(pointsMM.count)

        let count = pointsMM.count
        for i in 1...count {
            let p = pointsMM[i % count]
            let nx = p.x * 1e-3
            let ny = p.y * 1e-3
            let dx = nx - px.last!
            let dy = ny - py.last!
            let len = hypot(dx, dy)
            if len > 1e-9 {
                px.append(nx)
                py.append(ny)
                ux.append(dx / len)
                uy.append(dy / len)
                segL.append(len)
            }
        }

        let n = segL.count
        guard n >= 1 else {
            return ContourTrajectory(contour: contour, dtS: dtS, durationS: 0, pathLengthM: 0, xM: [], yM: [], speedMPerS: [], cornerSpeedsMPerS: [])
        }

        var vc = [Double](repeating: feed, count: n + 1)
        vc[0] = 0.0
        vc[n] = 0.0

        // Vertex speed limits from turning angle theta
        if n >= 2 {
            for i in 1..<n {
                let dot = min(1.0, max(-1.0, ux[i - 1] * ux[i] + uy[i - 1] * uy[i]))
                let theta = acos(dot)
                if theta > 1e-4 {
                    let s = sin((.pi - theta) * 0.5)
                    let vLimit = sqrt(acc * tol * s / max(1.0 - s, 1e-9))
                    if vLimit < vc[i] { vc[i] = vLimit }
                }
            }
        }

        // Forward acceleration pass
        for i in 1...n {
            let vReach = sqrt(vc[i - 1] * vc[i - 1] + 2.0 * acc * segL[i - 1])
            if vReach < vc[i] { vc[i] = vReach }
        }
        // Backward deceleration pass
        for i in stride(from: n - 1, through: 0, by: -1) {
            let vReach = sqrt(vc[i + 1] * vc[i + 1] + 2.0 * acc * segL[i])
            if vReach < vc[i] { vc[i] = vReach }
        }

        var segVp = [Double](repeating: 0.0, count: n)
        var segTa = [Double](repeating: 0.0, count: n)
        var segTcr = [Double](repeating: 0.0, count: n)
        var segTd = [Double](repeating: 0.0, count: n)
        var totalTime = 0.0
        var totalLength = 0.0

        for i in 0..<n {
            let v0 = vc[i]
            let v1 = vc[i + 1]
            let l = segL[i]
            totalLength += l
            let vp = min(feed, sqrt((2.0 * acc * l + v0 * v0 + v1 * v1) * 0.5))
            let ta = max(0.0, (vp - v0) / acc)
            let td = max(0.0, (vp - v1) / acc)
            let da = (vp * vp - v0 * v0) / (2.0 * acc)
            let dd = (vp * vp - v1 * v1) / (2.0 * acc)
            let tcr = max(l - da - dd, 0.0) / max(vp, 1e-9)
            segVp[i] = vp
            segTa[i] = ta
            segTcr[i] = tcr
            segTd[i] = td
            totalTime += ta + tcr + td
        }

        let est = Int(ceil(totalTime / dtS)) + 4
        var outX: [Double] = []
        var outY: [Double] = []
        var outV: [Double] = []
        outX.reserveCapacity(est)
        outY.reserveCapacity(est)
        outV.reserveCapacity(est)

        var t = 0.0
        for i in 0..<n {
            let v0 = vc[i]
            let vp = segVp[i]
            let ta = segTa[i]
            let tcr = segTcr[i]
            let td = segTd[i]
            let l = segL[i]
            let segT = ta + tcr + td

            let k0 = Int(ceil(t / dtS))
            let k1 = Int(ceil((t + segT) / dtS))
            if k1 > k0 {
                let x0 = px[i], y0 = py[i]
                let dux = ux[i], duy = uy[i]
                for k in k0..<k1 {
                    let tau = Double(k) * dtS - t
                    let tauA = min(tau, ta)
                    let tauC = min(max(tau - ta, 0.0), tcr)
                    let tauD = min(max(tau - ta - tcr, 0.0), td)
                    let s = min(
                        l,
                        v0 * tauA + 0.5 * acc * tauA * tauA
                        + vp * tauC
                        + vp * tauD - 0.5 * acc * tauD * tauD
                    )
                    let v: Double
                    if tau <= ta {
                        v = v0 + acc * tau
                    } else if tau <= ta + tcr {
                        v = vp
                    } else {
                        v = max(0.0, vp - acc * (tau - ta - tcr))
                    }
                    outX.append(x0 + s * dux)
                    outY.append(y0 + s * duy)
                    outV.append(v)
                }
            }
            t += segT
        }

        return ContourTrajectory(
            contour: contour,
            dtS: dtS,
            durationS: totalTime,
            pathLengthM: totalLength,
            xM: outX,
            yM: outY,
            speedMPerS: outV,
            cornerSpeedsMPerS: vc
        )
    }

    public static func buildTimeline(
        trajectories: [ContourTrajectory],
        rapidSpeedMPerS: Double = 1.2,
        displayDTS: Double = 0.0025
    ) -> [TrajectorySample] {
        var samples: [TrajectorySample] = []
        var clock = 0.0
        var lastX = 0.0
        var lastY = 0.0

        for traj in trajectories {
            guard !traj.xM.isEmpty else { continue }
            let sx = traj.xM[0], sy = traj.yM[0]
            let dist = hypot(sx - lastX, sy - lastY)
            if dist > 1e-6 {
                let rapidT = max(0.015, dist / max(0.1, rapidSpeedMPerS))
                let steps = max(4, Int(ceil(rapidT / displayDTS)))
                for s in 0..<steps {
                    let u = Double(s) / Double(steps)
                    let e = u * u * (3.0 - 2.0 * u)
                    samples.append(TrajectorySample(
                        timeS: clock + u * rapidT,
                        xM: lastX + (sx - lastX) * e,
                        yM: lastY + (sy - lastY) * e,
                        speedMPerS: rapidSpeedMPerS * 6.0 * u * (1.0 - u),
                        laserOn: false,
                        contour: traj.contour
                    ))
                }
                clock += rapidT
            }

            let step = max(1, Int(round(displayDTS / traj.dtS)))
            var idx = 0
            while idx < traj.xM.count {
                samples.append(TrajectorySample(
                    timeS: clock + Double(idx) * traj.dtS,
                    xM: traj.xM[idx],
                    yM: traj.yM[idx],
                    speedMPerS: traj.speedMPerS[idx],
                    laserOn: true,
                    contour: traj.contour
                ))
                idx += step
            }
            let last = traj.xM.count - 1
            samples.append(TrajectorySample(
                timeS: clock + traj.durationS,
                xM: traj.xM[last],
                yM: traj.yM[last],
                speedMPerS: 0.0,
                laserOn: false,
                contour: traj.contour
            ))
            clock += traj.durationS
            lastX = traj.xM[last]
            lastY = traj.yM[last]
        }
        return samples
    }
}
