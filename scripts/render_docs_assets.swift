import AppKit
import SwiftUI

struct DocWindowChrome<Content: View>: View {
    @ObservedObject var model: SimulationModel
    let activeMode: ViewMode
    @ViewBuilder let detail: () -> Content

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                HStack(spacing: 7) {
                    Circle().fill(Color(red: 1.0, green: 0.37, blue: 0.34)).frame(width: 11, height: 11)
                    Circle().fill(Color(red: 1.0, green: 0.74, blue: 0.18)).frame(width: 11, height: 11)
                    Circle().fill(Color(red: 0.15, green: 0.79, blue: 0.25)).frame(width: 11, height: 11)
                }
                .padding(.leading, 4)

                Text("P-SFLS")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.primary)

                Spacer()

                HStack(spacing: 2) {
                    ForEach(ViewMode.allCases) { mode in
                        Text(mode.rawValue)
                            .font(.system(size: 11.5, weight: mode == activeMode ? .semibold : .regular))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(
                                mode == activeMode ? Color.accentColor.opacity(0.18) : Color.clear,
                                in: RoundedRectangle(cornerRadius: 5)
                            )
                            .foregroundStyle(mode == activeMode ? Color.accentColor : .secondary)
                    }
                }
                .padding(2)
                .background(Color.secondary.opacity(0.10), in: RoundedRectangle(cornerRadius: 6))

                Spacer()

                Text(String(format: "Solved in %.1f ms", model.result.summary.solveTimeMs))
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.secondary.opacity(0.12), in: Capsule())
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(Color(nsColor: .windowBackgroundColor))

            Divider()

            HStack(spacing: 0) {
                InspectorSidebar(model: model)
                    .frame(width: 274)
                Divider()
                detail()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(width: 1060, height: 700)
        .background(Color(nsColor: .windowBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .stroke(Color.primary.opacity(0.18), lineWidth: 1)
        )
    }
}

@MainActor
@main
enum RenderDocsAssets {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.appearance = NSAppearance(named: .darkAqua)

        let outDir = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("docs/assets")
        try? FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

        let model = SimulationModel()
        model.isPlaying = false
        // Warm up once so displayed solve time reflects steady-state performance (~20-25 ms)
        model.recompute()

        // 1. Hero Laser Path screenshot
        model.applyPreset(.looseSleeve)
        model.viewMode = .laserPath
        model.showFullStrip = false
        model.currentTimeS = model.playbackDurationS * 0.58
        capture(
            DocWindowChrome(model: model, activeMode: .laserPath) { LaserPathView(model: model) },
            size: NSSize(width: 1060, height: 700),
            to: outDir.appendingPathComponent("hero_laser_path.png")
        )

        // 2. 2D Thermal Cross-Section screenshot
        model.applyPreset(.looseSleeve)
        model.viewMode = .crossSection
        model.thermalProgress = 0.52
        capture(
            DocWindowChrome(model: model, activeMode: .crossSection) { CrossSectionView(model: model) },
            size: NSSize(width: 1060, height: 700),
            to: outDir.appendingPathComponent("thermal_cross_section.png")
        )

        // 3. Traces screenshot
        model.applyPreset(.tightFit)
        model.viewMode = .traces
        capture(
            DocWindowChrome(model: model, activeMode: .traces) { TracesView(model: model) },
            size: NSSize(width: 1060, height: 700),
            to: outDir.appendingPathComponent("traces.png")
        )

        print("Rendered native AppKit-hosted SwiftUI screenshots -> \(outDir.path)")
    }

    static func capture<V: View>(_ rootView: V, size: NSSize, to url: URL) {
        let host = NSHostingView(rootView: rootView)
        host.frame = NSRect(origin: .zero, size: size)
        host.appearance = NSAppearance(named: .darkAqua)

        let window = NSWindow(
            contentRect: NSRect(origin: NSPoint(x: -4000, y: -4000), size: size),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.appearance = NSAppearance(named: .darkAqua)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.contentView = host
        window.layoutIfNeeded()
        host.layoutSubtreeIfNeeded()

        // Allow SwiftUI/AppKit one short runloop cycle to complete layout & slider rendering
        RunLoop.main.run(until: Date().addingTimeInterval(0.12))
        host.layoutSubtreeIfNeeded()

        let scale = 2
        let pixW = Int(size.width) * scale
        let pixH = Int(size.height) * scale
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: pixW,
            pixelsHigh: pixH,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            fputs("Failed to allocate bitmap rep for \(url.lastPathComponent)\n", stderr)
            exit(1)
        }
        rep.size = size
        host.cacheDisplay(in: host.bounds, to: rep)

        guard let png = rep.representation(using: .png, properties: [:]) else {
            fputs("Failed to encode PNG for \(url.lastPathComponent)\n", stderr)
            exit(1)
        }
        do {
            try png.write(to: url, options: .atomic)
            print("  wrote \(url.lastPathComponent) (\(pixW)x\(pixH))")
        } catch {
            fputs("Write error: \(error)\n", stderr)
            exit(1)
        }
        window.orderOut(nil)
    }
}
