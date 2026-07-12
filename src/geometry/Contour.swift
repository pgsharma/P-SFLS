import Foundation

public struct Vec2: Codable, Hashable, Sendable {
    public var x: Double
    public var y: Double

    public init(_ x: Double, _ y: Double) {
        self.x = x
        self.y = y
    }

    public func distance(to other: Vec2) -> Double {
        hypot(other.x - x, other.y - y)
    }
}

public enum ContourID: String, CaseIterable, Codable, Identifiable, Sendable {
    case rotorIn = "rotor_in"
    case rotorOut = "rotor_out"
    case statorIn = "stator_in"
    case statorOut = "stator_out"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .rotorIn: return "Rotor Bore"
        case .rotorOut: return "Rotor OD"
        case .statorIn: return "Stator Slots"
        case .statorOut: return "Stator OD"
        }
    }
}

public struct ContourSet: Sendable {
    public var loops: [ContourID: [Vec2]]   // coordinates in mm

    public init(loops: [ContourID: [Vec2]]) {
        self.loops = loops
    }

    public func pointsMM(for id: ContourID) -> [Vec2] {
        loops[id] ?? []
    }

    public func perimeterMM(for id: ContourID) -> Double {
        let pts = pointsMM(for: id)
        guard pts.count >= 2 else { return 0.0 }
        var total = 0.0
        for i in 0..<(pts.count - 1) {
            total += pts[i].distance(to: pts[i + 1])
        }
        total += pts[pts.count - 1].distance(to: pts[0])
        return total
    }

    public var totalCutLengthMM: Double {
        ContourID.allCases.reduce(0.0) { $0 + perimeterMM(for: $1) }
    }

    public static func loadJSON(from url: URL) -> ContourSet? {
        guard let data = try? Data(contentsOf: url),
              let raw = try? JSONDecoder().decode([String: [[Double]]].self, from: data) else {
            return nil
        }
        var loops: [ContourID: [Vec2]] = [:]
        for id in ContourID.allCases {
            guard let coords = raw[id.rawValue], coords.count >= 3 else { return nil }
            loops[id] = coords.compactMap { p in p.count >= 2 ? Vec2(p[0], p[1]) : nil }
        }
        return ContourSet(loops: loops)
    }

    public static func loadDefault(spec: LaminationSpec = LaminationSpec(), relativeTo baseDir: URL? = nil) -> (set: ContourSet, sourcePath: String?) {
        var candidates: [URL] = []
        if let baseDir {
            candidates.append(baseDir.appendingPathComponent("data/stator_24s20p.json"))
        }
        if let bundled = Bundle.main.url(forResource: "stator_24s20p", withExtension: "json") {
            candidates.append(bundled)
        }
        candidates.append(Bundle.main.bundleURL.appendingPathComponent("Contents/Resources/stator_24s20p.json"))
        candidates.append(URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("data/stator_24s20p.json"))

        for url in candidates {
            if let loaded = loadJSON(from: url) {
                return (loaded, url.path)
            }
        }
        return (parametric(spec: spec), nil)
    }

    /// Parametric 24-slot / 20-pole fallback when no external contour JSON is present.
    public static func parametric(spec: LaminationSpec = LaminationSpec()) -> ContourSet {
        func circle(_ r: Double, n: Int) -> [Vec2] {
            (0..<n).map { i in
                let a = 2.0 * .pi * Double(i) / Double(n)
                return Vec2(r * cos(a), r * sin(a))
            }
        }

        let rBore = spec.statorBoreMM * 0.5
        let rOut = spec.statorODMM * 0.5
        let rBack = rOut - spec.yokeWidthMM
        let rTip = rBore + 1.4
        let slots = max(6, spec.slots)
        let pitch = 2.0 * .pi / Double(slots)
        let openHalf = (2.01 / rBore) * 0.5
        let slotHalf = pitch * 0.27

        var statorIn: [Vec2] = []
        statorIn.reserveCapacity(slots * 12)
        for s in 0..<slots {
            let c = Double(s) * pitch
            let a0 = c - pitch * 0.5 + openHalf
            let a1 = c - openHalf
            for k in 0...4 {
                let a = a0 + (a1 - a0) * Double(k) / 4.0
                statorIn.append(Vec2(rBore * cos(a), rBore * sin(a)))
            }
            let sL = c - slotHalf, sR = c + slotHalf
            let oL = c - openHalf, oR = c + openHalf
            statorIn.append(Vec2(rTip * cos(oL), rTip * sin(oL)))
            statorIn.append(Vec2(rTip * cos(sL), rTip * sin(sL)))
            statorIn.append(Vec2(rBack * cos(sL), rBack * sin(sL)))
            statorIn.append(Vec2(rBack * cos(c), rBack * sin(c)))
            statorIn.append(Vec2(rBack * cos(sR), rBack * sin(sR)))
            statorIn.append(Vec2(rTip * cos(sR), rTip * sin(sR)))
            statorIn.append(Vec2(rTip * cos(oR), rTip * sin(oR)))
        }

        return ContourSet(loops: [
            .rotorIn: circle(spec.rotorBoreMM * 0.5, n: 96),
            .rotorOut: circle(spec.rotorODMM * 0.5, n: 112),
            .statorIn: statorIn,
            .statorOut: circle(rOut, n: 144)
        ])
    }
}
