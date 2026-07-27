import AppKit
import SwiftUI

@main
struct PSFLSApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @StateObject private var model = SimulationModel()

    var body: some Scene {
        WindowGroup("P-SFLS — Pragun's Superfast Laser Simulation") {
            MainWindowView(model: model)
                .frame(minWidth: 940, minHeight: 600)
        }
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Open Problem Deck…") { model.openDeckPanel() }
                    .keyboardShortcut("o", modifiers: .command)
                Button("Save Problem Deck…") { model.saveDeckPanel() }
                    .keyboardShortcut("s", modifiers: .command)
                Divider()
                Button("Export CSV / JSON…") { model.exportCSVPanel() }
                    .keyboardShortcut("e", modifiers: .command)
            }
            CommandMenu("Simulation") {
                Button(model.isPlaying ? "Pause" : "Play") { model.togglePlay() }
                    .keyboardShortcut(.space, modifiers: [])
                Button("Reset Playback") { model.resetPlayback() }
                    .keyboardShortcut("r", modifiers: .command)
                Divider()
                Button("Laser Path") { model.viewMode = .laserPath }
                    .keyboardShortcut("1", modifiers: .command)
                Button("Drop & Press") { model.viewMode = .crossSection }
                    .keyboardShortcut("2", modifiers: .command)
                Button("Traces") { model.viewMode = .traces }
                    .keyboardShortcut("3", modifiers: .command)
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}

struct MainWindowView: View {
    @ObservedObject var model: SimulationModel

    var body: some View {
        NavigationSplitView {
            InspectorSidebar(model: model)
                .navigationSplitViewColumnWidth(min: 255, ideal: 275, max: 320)
        } detail: {
            detailContent
        }
        .toolbar {
            ToolbarItem(placement: .navigation) {
                Picker("View", selection: $model.viewMode) {
                    ForEach(ViewMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 280)
            }

            ToolbarItemGroup(placement: .primaryAction) {
                Picker("Speed", selection: $model.playbackSpeed) {
                    Text("1×").tag(1.0)
                    Text("2×").tag(2.0)
                    Text("5×").tag(5.0)
                    Text("15×").tag(15.0)
                }
                .pickerStyle(.menu)
                .frame(width: 62)

                Button(action: model.openDeckPanel) {
                    Label("Open Deck", systemImage: "folder")
                }
                .help("Open JSON problem deck (⌘O)")

                Button(action: model.exportCSVPanel) {
                    Label("Export", systemImage: "square.and.arrow.up")
                }
                .help("Export summary.json and CSV traces (⌘E)")

                Text(String(format: "%.1f ms", model.result.summary.solveTimeMs))
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.secondary.opacity(0.12), in: Capsule())
                    .help("Full kernel solve time (kinematics + 4 kHz ODE + 2D thermal FV)")
            }
        }
    }

    @ViewBuilder
    private var detailContent: some View {
        switch model.viewMode {
        case .laserPath:
            LaserPathView(model: model)
        case .crossSection:
            CrossSectionView(model: model)
        case .traces:
            TracesView(model: model)
        }
    }
}
