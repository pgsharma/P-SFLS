import Foundation

@main
enum PSFLSCLI {
    static func main() {
        let args = Array(CommandLine.arguments.dropFirst())
        if args.contains("--help") || args.contains("-h") {
            printUsage()
            return
        }

        var deckURL: URL?
        var outDir: URL?
        var sweepGap = false

        var i = 0
        while i < args.count {
            let a = args[i]
            if a == "--out", i + 1 < args.count {
                outDir = URL(fileURLWithPath: args[i + 1])
                i += 2
            } else if a == "--sweep-gap" {
                sweepGap = true
                i += 1
            } else if !a.hasPrefix("-") {
                deckURL = URL(fileURLWithPath: a)
                i += 1
            } else {
                fputs("Unknown option: \(a)\n", stderr)
                printUsage()
                exit(2)
            }
        }

        let deck: ProblemDeck
        if let url = deckURL {
            do {
                deck = try ProblemDeck.load(from: url)
            } catch {
                fputs("Failed to read deck \(url.path): \(error)\n", stderr)
                exit(1)
            }
        } else {
            deck = .looseSleeveBaseline()
        }

        let loaded = ContourSet.loadDefault(spec: deck.lamination)

        if sweepGap {
            runGapSweep(deck: deck)
            return
        }

        let result = SolverDriver.solve(deck: deck, contours: loaded.set)
        printReport(result)

        if let outDir {
            do {
                try SolverDriver.exportResults(result, to: outDir)
                print("Exported summary.json, dynamics.csv, thermal.csv -> \(outDir.path)")
            } catch {
                fputs("Export error: \(error)\n", stderr)
                exit(1)
            }
        }
    }

    static func runGapSweep(deck: ProblemDeck) {
        print("P-SFLS Radial Air-Gap Thermal Sweep (\(deck.lamination.statorODMM) mm OD, \(String(format: "%.1f", deck.lamination.stackHeightMM)) mm stack, \(Int(deck.press.platenTempC)) C)")
        print("--------------------------------------------------------------------------")
        print("  gap_um   h_out (W/m2K)   h_in (W/m2K)   heat_up_s   heat_up_min   ratio")
        var base = deck
        let gapsUm = [20.0, 40.0, 75.0, 150.0, 250.0, 450.0]
        var refS = 1.0
        for (idx, g) in gapsUm.enumerated() {
            base.cell.sleeveRadialClearanceMM = g * 1e-3
            base.cell.postRadialClearanceMM = g * 1e-3
            let th = AxisymmetricHeatFV.solve(lam: base.lamination, cell: base.cell, press: base.press)
            if idx == 0 { refS = th.heatUpS }
            print(String(format: "  %6.0f   %13.1f   %12.1f   %9.1f   %11.2f   %5.2fx",
                         g, th.outerConductanceWPerM2K, th.innerConductanceWPerM2K,
                         th.heatUpS, th.heatUpS / 60.0, th.heatUpS / refS))
        }
    }

    static func printReport(_ r: SolveResult) {
        let s = r.summary
        print("==========================================================================")
        print("P-SFLS :: \(s.deckName)  (solved in \(String(format: "%.1f", s.solveTimeMs)) ms)")
        print("==========================================================================")
        print(String(format: "  Contours        : %.1f mm total | %.2f s cut/sheet | %.2f s/sheet total",
                     s.totalCutLengthMM, s.laserCutPerSheetS, s.totalPerSheetS))
        print(String(format: "  Stage dynamics  : %.1f um off-path (limit 20 um) | %.1f N RMS / %.1f N peak (cont %.0f N) | f_n %.0f Hz",
                     s.maxOffPathUm, s.rmsForceN, s.peakForceN, s.continuousForceLimitN, s.beltRingingHz))
        print(String(format: "  Laydown         : %.2f g ring | %.2f mm droop | %.1f N tab shear | 3-step preheat %.0f C",
                     r.laydown.statorSheetMassG, s.singleTabDroopMM, s.tabShearForceN, s.stripPreheat3StepsC))
        print(String(format: "  Nest clearances : %.0f um/side OD (sleeve Ø%.2f) | %.0f um/side bore (post Ø%.2f)",
                     s.odRadialGapUm, r.deck.cell.nestSleeveBoreMM(for: r.deck.lamination),
                     s.boreRadialGapUm, r.deck.cell.pressPostODMM(for: r.deck.lamination)))
        print(String(format: "  Hot press (%.0fC): %.1f s heat-up (20 um ref %.1f s | faces-only %.1f s) | %.2f kN stator",
                     r.deck.press.platenTempC, s.heatUpS, s.tightFit20umRefS, s.facesOnlyRefS, s.statorPressForceKN))
        print(String(format: "  Cycle rollup    : %.1f min stacking + %.1f min press/cool = %.1f min total",
                     s.stackingMinutes, (s.totalPressS + r.deck.press.coolSeconds + 18.0) / 60.0, s.totalCycleMinutes))
        print("==========================================================================")
    }

    static func printUsage() {
        print("""
        Usage: psfls [deck.json] [--out <dir>] [--sweep-gap]

        Options:
          deck.json      Problem deck file (default: 24s20p loose-sleeve baseline)
          --out <dir>    Export summary.json, dynamics.csv, and thermal.csv
          --sweep-gap    Run radial sleeve/post air-gap thermal sweep (20..450 um)
          -h, --help     Show this help text
        """)
    }
}
