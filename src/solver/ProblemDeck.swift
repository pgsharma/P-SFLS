import Foundation

public struct ProblemDeck: Codable, Equatable, Sendable {
    public var name: String
    public var description: String
    public var lamination: LaminationSpec
    public var cell: CellGeometry
    public var stage: StageParameters
    public var press: PressParameters

    public init(
        name: String = "24s20p Stator — Loose Sleeve (450/430 um)",
        description: String = "24-slot / 20-pole BLDC stator (111.1 mm OD) in a loose-fit heated sleeve (450 um OD / 430 um bore radial clearance) at 40 m/min, 2 g.",
        lamination: LaminationSpec = LaminationSpec(),
        cell: CellGeometry = CellGeometry(),
        stage: StageParameters = StageParameters(),
        press: PressParameters = PressParameters()
    ) {
        self.name = name
        self.description = description
        self.lamination = lamination
        self.cell = cell
        self.stage = stage
        self.press = press
    }

    public static func load(from url: URL) throws -> ProblemDeck {
        let data = try Data(contentsOf: url)
        return try JSONDecoder().decode(ProblemDeck.self, from: data)
    }

    public func save(to url: URL) throws {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try enc.encode(self)
        try data.write(to: url, options: .atomic)
    }

    public static func looseSleeveBaseline() -> ProblemDeck {
        ProblemDeck()
    }

    public static func tightFit20um() -> ProblemDeck {
        var deck = ProblemDeck(
            name: "24s20p Stator — Tight Fit (20 um)",
            description: "24-slot / 20-pole BLDC stator with precision 20 um radial sleeve and bore-post clearance for rapid radial conduction."
        )
        deck.cell.sleeveRadialClearanceMM = 0.02
        deck.cell.postRadialClearanceMM = 0.02
        return deck
    }

    public static func highSpeed5g() -> ProblemDeck {
        var deck = ProblemDeck(
            name: "24s20p Stator — High-Speed 5g (40 um)",
            description: "High-throughput 50 m/min, 5 g belt stage (0.8 kg head, 2.0 kN/mm belt, ZV shaping) with 40 um press clearance."
        )
        deck.stage.feedMPerMin = 50.0
        deck.stage.accelG = 5.0
        deck.stage.stageMassKg = 0.8
        deck.stage.beltStiffnessKNPerMM = 2.0
        deck.stage.inputShaping = true
        deck.cell.sleeveRadialClearanceMM = 0.04
        deck.cell.postRadialClearanceMM = 0.04
        return deck
    }
}
