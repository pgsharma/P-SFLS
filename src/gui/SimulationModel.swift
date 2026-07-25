import AppKit
import Combine
import Foundation
import SwiftUI

enum ViewMode: String, CaseIterable, Identifiable {
    case laserPath = "Laser Path"
    case crossSection = "Drop & Press"
    case traces = "Traces"

    var id: String { rawValue }
}

enum DeckPreset: String, CaseIterable, Identifiable {
    case looseSleeve = "Loose Sleeve (450 µm)"
    case tightFit = "Tight Fit (20 µm)"
    case highSpeed = "High Speed 5g (40 µm)"
    case custom = "Custom"

    var id: String { rawValue }
}

@MainActor
final class SimulationModel: ObservableObject {
    @Published var deck: ProblemDeck
    @Published var preset: DeckPreset = .looseSleeve
    @Published var result: SolveResult
    @Published var viewMode: ViewMode = .laserPath

    // Playback state
    @Published var isPlaying: Bool = true
    @Published var playbackSpeed: Double = 2.0
    @Published var currentTimeS: Double = 0.0
    @Published var thermalProgress: Double = 0.65
    @Published var showFullStrip: Bool = false
    @Published var statusMessage: String?

    let contours: ContourSet
    private var timer: Timer?
    private var isApplyingPreset = false

    init() {
        let initialDeck = ProblemDeck.looseSleeveBaseline()
        let loaded = ContourSet.loadDefault(spec: initialDeck.lamination)
        self.contours = loaded.set
        self.deck = initialDeck
        self.result = SolverDriver.solve(deck: initialDeck, contours: loaded.set)
        startTimer()
    }

    var playbackDurationS: Double {
        result.playback.last?.timeS ?? 1.0
    }

    var currentSampleIndex: Int {
        let samples = result.playback
        guard !samples.isEmpty else { return 0 }
        // Binary search for currentTimeS
        var lo = 0
        var hi = samples.count - 1
        while lo < hi {
            let mid = (lo + hi + 1) / 2
            if samples[mid].timeS <= currentTimeS {
                lo = mid
            } else {
                hi = mid - 1
            }
        }
        return lo
    }

    var currentSample: TrajectorySample? {
        let samples = result.playback
        guard !samples.isEmpty else { return nil }
        return samples[currentSampleIndex]
    }

    func applyPreset(_ newPreset: DeckPreset) {
        guard newPreset != .custom else { return }
        isApplyingPreset = true
        preset = newPreset
        switch newPreset {
        case .looseSleeve: deck = .looseSleeveBaseline()
        case .tightFit: deck = .tightFit20um()
        case .highSpeed: deck = .highSpeed5g()
        case .custom: break
        }
        isApplyingPreset = false
        recompute()
    }

    func markCustomAndRecompute() {
        if !isApplyingPreset {
            preset = .custom
        }
        recompute()
    }

    func recompute() {
        let newResult = SolverDriver.solve(deck: deck, contours: contours)
        self.result = newResult
        if currentTimeS > playbackDurationS {
            currentTimeS = 0.0
        }
    }

    func togglePlay() {
        isPlaying.toggle()
    }

    func resetPlayback() {
        currentTimeS = 0.0
        thermalProgress = 0.0
    }

    func openDeckPanel() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.canChooseDirectories = false
        panel.message = "Open a P-SFLS problem deck (.json)"
        if panel.runModal() == .OK, let url = panel.url {
            do {
                let loadedDeck = try ProblemDeck.load(from: url)
                isApplyingPreset = true
                deck = loadedDeck
                preset = .custom
                isApplyingPreset = false
                recompute()
                statusMessage = "Loaded \(url.lastPathComponent)"
            } catch {
                statusMessage = "Load failed: \(error.localizedDescription)"
            }
        }
    }

    func saveDeckPanel() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "custom_deck.json"
        panel.message = "Save current P-SFLS problem deck"
        if panel.runModal() == .OK, let url = panel.url {
            do {
                try deck.save(to: url)
                statusMessage = "Saved \(url.lastPathComponent)"
            } catch {
                statusMessage = "Save failed: \(error.localizedDescription)"
            }
        }
    }

    func exportCSVPanel() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = "Export Here"
        panel.message = "Export summary.json, dynamics.csv, and thermal.csv"
        if panel.runModal() == .OK, let url = panel.url {
            do {
                try SolverDriver.exportResults(result, to: url)
                statusMessage = "Exported to \(url.lastPathComponent)/"
            } catch {
                statusMessage = "Export failed: \(error.localizedDescription)"
            }
        }
    }

    private func startTimer() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.tick(dt: 1.0 / 60.0)
            }
        }
    }

    private func tick(dt: Double) {
        guard isPlaying else { return }
        if viewMode == .laserPath {
            let dur = max(0.1, playbackDurationS)
            currentTimeS += dt * playbackSpeed
            if currentTimeS >= dur {
                currentTimeS = currentTimeS.truncatingRemainder(dividingBy: dur)
            }
        } else if viewMode == .crossSection {
            let dur = max(10.0, result.thermal.heatUpS)
            let rate = (dt * playbackSpeed * 12.0) / dur
            thermalProgress += rate
            if thermalProgress > 1.0 {
                thermalProgress = 0.0
            }
        }
    }
}
