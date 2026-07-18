import Foundation

public struct LaydownResult: Codable, Sendable {
    public var statorSheetMassG: Double
    public var statorDroopMM: Double
    public var tabShearForceN: Double
    public var freeFallMs: Double
    public var settle20umMs: Double
    public var settle10umMs: Double
    public var tamper2umMs: Double
    public var stripPreheat1StepC: Double
    public var stripPreheat3StepsC: Double
    public var odRadialGapUm: Double
    public var boreRadialGapUm: Double
}

public enum LaydownMechanics {
    public static let rhoSteel = 7650.0   // kg/m^3
    public static let cpSteel = 480.0     // J/(kg*K)
    public static let eSteel = 200.0e9    // Pa
    public static let muAir = 1.8e-5      // Pa*s
    public static let kAir = 0.03         // W/(m*K)
    public static let tabShearPa = 0.6 * 450.0e6

    public static func evaluate(
        lam: LaminationSpec,
        cell: CellGeometry,
        nestTempC: Double,
        ambientTempC: Double,
        sheetStepS: Double
    ) -> LaydownResult {
        let t = lam.sheetThicknessM
        let rOut = lam.statorOuterRadiusM
        let rIn = lam.statorInnerRadiusM
        let area = lam.statorRingAreaM2
        let massKg = rhoSteel * area * t
        let weightN = massKg * 9.81
        let width = max(1e-3, rOut - rIn)

        // Single-tab cantilever droop: W * (2 r_out)^3 / (8 E I)
        let I = 2.0 * width * pow(t, 3.0) / 12.0
        let droopM = weightN * pow(2.0 * rOut, 3.0) / (8.0 * eSteel * I)

        // Tab shear force across all micro-joints
        let tabPushN = Double(cell.tabCount) * (cell.tabWidthMM * 1e-3) * t * tabShearPa

        // 1D strip squeeze-film settling time t = mu * b^2 / (2 * p * h^2)
        let b = lam.yokeWidthMM * 1e-3
        let wPress = rhoSteel * 9.81 * t
        let settle20 = muAir * b * b / (2.0 * wPress * pow(20e-6, 2.0))
        let settle10 = muAir * b * b / (2.0 * wPress * pow(10e-6, 2.0))
        let tamper2 = muAir * b * b / (2.0 * 1000.0 * pow(2e-6, 2.0))

        let dropGapM = max(0.1e-3, cell.stripToNestGapM)
        let fallMs = sqrt(2.0 * dropGapM / 9.81) * 1e3

        // Lumped-capacitance strip preheat over hot nest across air gap + radiation
        let hAirRad = kAir / dropGapM + 10.0
        let tauSheet = rhoSteel * cpSteel * t / hAirRad
        let dT = nestTempC - ambientTempC
        let pre1 = nestTempC - dT * exp(-1.0 * sheetStepS / tauSheet)
        let pre3 = nestTempC - dT * exp(-3.0 * sheetStepS / tauSheet)

        return LaydownResult(
            statorSheetMassG: massKg * 1e3,
            statorDroopMM: droopM * 1e3,
            tabShearForceN: tabPushN,
            freeFallMs: fallMs,
            settle20umMs: settle20 * 1e3,
            settle10umMs: settle10 * 1e3,
            tamper2umMs: tamper2 * 1e3,
            stripPreheat1StepC: pre1,
            stripPreheat3StepsC: pre3,
            odRadialGapUm: cell.sleeveRadialClearanceMM * 1e3,
            boreRadialGapUm: cell.postRadialClearanceMM * 1e3
        )
    }
}
