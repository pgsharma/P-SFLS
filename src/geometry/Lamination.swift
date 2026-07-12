import Foundation

public struct LaminationSpec: Codable, Equatable, Sendable {
    public var statorODMM: Double = 111.10
    public var statorBoreMM: Double = 68.86
    public var rotorODMM: Double = 62.20
    public var rotorBoreMM: Double = 53.80
    public var slots: Int = 24
    public var poles: Int = 20
    public var sheetThicknessMM: Double = 0.20
    public var coatThicknessMM: Double = 0.01
    public var sheetCount: Int = 140
    public var statorRingAreaMM2: Double = 3117.86
    public var rotorRingAreaMM2: Double = 671.34
    public var yokeWidthMM: Double = 6.0

    public init() {}

    // Derived dimensions (mm)
    public var pitchMM: Double { sheetThicknessMM + coatThicknessMM }
    public var stackHeightMM: Double { Double(sheetCount) * pitchMM }
    public var totalRingAreaMM2: Double { statorRingAreaMM2 + rotorRingAreaMM2 }

    // SI unit accessors (m, m^2)
    public var statorOuterRadiusM: Double { statorODMM * 0.5e-3 }
    public var statorInnerRadiusM: Double { statorBoreMM * 0.5e-3 }
    public var stackHeightM: Double { stackHeightMM * 1e-3 }
    public var sheetThicknessM: Double { sheetThicknessMM * 1e-3 }
    public var statorRingAreaM2: Double { statorRingAreaMM2 * 1e-6 }
    public var totalRingAreaM2: Double { totalRingAreaMM2 * 1e-6 }
}

public struct CellGeometry: Codable, Equatable, Sendable {
    public var stripWidthMM: Double = 150.0
    public var stripPitchMM: Double = 120.0
    public var stripZMM: Double = 300.0
    public var nestTopZMM: Double = 299.5
    public var platformStopZMM: Double = 264.0
    public var nestSleeveDepthMM: Double = 40.0

    /// Radial clearance per side between stator OD and heated stacking sleeve (mm).
    public var sleeveRadialClearanceMM: Double = 0.45

    /// Radial clearance per side between stator bore and heated press bore post (mm).
    public var postRadialClearanceMM: Double = 0.43

    public var platformRadialClearanceMM: Double = 1.00
    public var tabCount: Int = 3
    public var tabWidthMM: Double = 0.30

    public init() {}

    public func nestSleeveBoreMM(for lam: LaminationSpec) -> Double {
        lam.statorODMM + 2.0 * sleeveRadialClearanceMM
    }

    public func pressPostODMM(for lam: LaminationSpec) -> Double {
        max(10.0, lam.statorBoreMM - 2.0 * postRadialClearanceMM)
    }

    public func liftPlatformODMM(for lam: LaminationSpec) -> Double {
        max(20.0, nestSleeveBoreMM(for: lam) - 2.0 * platformRadialClearanceMM)
    }

    public var stripToNestGapMM: Double { stripZMM - nestTopZMM }
    public var stripToNestGapM: Double { stripToNestGapMM * 1e-3 }
    public var sleeveRadialClearanceM: Double { sleeveRadialClearanceMM * 1e-3 }
    public var postRadialClearanceM: Double { postRadialClearanceMM * 1e-3 }
}
