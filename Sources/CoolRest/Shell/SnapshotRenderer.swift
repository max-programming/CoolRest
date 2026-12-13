import AppKit
import SwiftUI

/// `CoolRest --snapshot <dir> [--appearance light|dark] [--scenario live|hot|charging|battery]`
/// renders each popover page, the Settings panes and the menu bar icons to PNG, then exits.
/// Lets you check the UI in both appearances without clicking the menu bar.
@MainActor
enum SnapshotRenderer {
    static func runIfRequested(monitor: ThermalMonitor) {
        let args = CommandLine.arguments
        guard let index = args.firstIndex(of: "--snapshot") else { return }
        let directory = args.dropFirst(index + 1).first ?? FileManager.default.currentDirectoryPath
        let scenario = value(after: "--scenario") ?? "live"
        if let appearance = value(after: "--appearance") {
            NSApp.appearance = NSAppearance(named: appearance == "dark" ? .darkAqua : .aqua)
        }
        run(monitor: monitor, directory: directory, scenario: scenario)
    }

    private static func value(after flag: String) -> String? {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: flag) else { return nil }
        return args.dropFirst(i + 1).first
    }

    private static func run(monitor: ThermalMonitor, directory: String, scenario: String) {
        if scenario == "live" {
            monitor.start()
            for _ in 0..<4 { RunLoop.current.run(until: Date().addingTimeInterval(1)); monitor.refreshAllNow() }
        } else {
            applyScenario(scenario, to: monitor)
        }
        let isDark = NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let scheme: ColorScheme = isDark ? .dark : .light
        let suffix = "\(scenario)-\(isDark ? "dark" : "light")"
        let output = URL(fileURLWithPath: directory, isDirectory: true)
        try? FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)

        let pages: [(String, PopoverRoute)] = [("overview", .overview), ("detail", .thermalDetail), ("docker", .dockerStacks)]
        for (name, route) in pages {
            let view = page(route, monitor: monitor)
                .frame(width: Theme.popoverWidth)
                .background(Theme.popoverBackground)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .padding(20)
                .background(Theme.snapshotBackground)
                .environment(\.colorScheme, scheme)
            let size = NSHostingView(rootView: view).fittingSize
            renderWindow(view, size: size, to: output.appendingPathComponent("\(name)-\(suffix).png"))
        }
        for pane in SettingsPane.allCases {
            renderWindow(SettingsView(monitor: monitor, initialPane: pane), size: CGSize(width: 680, height: 500),
                         to: output.appendingPathComponent("settings-\(pane.id.lowercased().replacingOccurrences(of: " ", with: "-"))-\(suffix).png"))
        }
        let icons: [(String, ThermalLevel, Bool, Bool)] = [
            ("cool", .cool, false, false), ("charging", .cool, true, false),
            ("fast", .cool, true, true), ("warm", .warm, true, true), ("hot", .hot, true, true)
        ]
        let strip = HStack(spacing: 18) {
            ForEach(icons, id: \.0) { icon in
                Image(nsImage: MenuBarIcon.image(tempC: 30 + icons.firstIndex { $0.0 == icon.0 }! * 3, watts: 64,
                                                 isCharging: icon.2, isFastCharging: icon.3, level: icon.1,
                                                 style: .dotAndTemp, useFahrenheit: false))
                    .foregroundStyle(Theme.text1)
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 30)
        .background(Theme.popoverBackground)
        .environment(\.colorScheme, scheme)
        renderWindow(strip, size: NSHostingView(rootView: strip).fittingSize, to: output.appendingPathComponent("menubar-\(suffix).png"))
        print("snapshots written to \(output.path)")
        exit(0)
    }

    @ViewBuilder private static func page(_ route: PopoverRoute, monitor: ThermalMonitor) -> some View {
        switch route {
        case .overview: OverviewView(monitor: monitor, openThermalDetail: {}, openDockerStacks: {}, openSettings: {})
        case .thermalDetail: ThermalDetailView(monitor: monitor, back: {})
        case .dockerStacks: DockerStacksView(monitor: monitor, back: {})
        }
    }

    /// Deterministic sample data for each scenario.
    private static func applyScenario(_ scenario: String, to monitor: ThermalMonitor) {
        var battery = BatteryTelemetry.empty
        battery.cycleCount = 156
        battery.healthPercent = 92
        battery.lifetimeAvgTempC = 29.4
        battery.lifetimeMaxTempC = 45
        battery.voltageV = 12.6
        let now = Date()
        var history: [ThermalSample] = []
        switch scenario {
        case "hot":
            battery.temperatureC = 42.6; battery.chargePercent = 67; battery.isCharging = true
            battery.isExternalConnected = true; battery.systemPowerInW = 109.5; battery.batteryPowerW = 88.4
            battery.systemLoadW = 21.1; battery.adapterWatts = 140; battery.adapterName = "140W USB-C Power Adapter"
            battery.adapterVoltageV = 28; battery.adapterCurrentA = 5; battery.amperageA = 7.0; battery.timeRemainingMinutes = 38
        case "charging":
            battery.temperatureC = 34.2; battery.chargePercent = 54; battery.isCharging = true
            battery.isExternalConnected = true; battery.systemPowerInW = 41; battery.batteryPowerW = 27.5
            battery.systemLoadW = 13.5; battery.adapterWatts = 96; battery.adapterName = "96W USB-C Power Adapter"
            battery.adapterVoltageV = 20; battery.adapterCurrentA = 4.7; battery.amperageA = 2.2; battery.timeRemainingMinutes = 64
        default: // battery
            battery.temperatureC = 31.4; battery.chargePercent = 71; battery.systemLoadW = 9.8
            battery.batteryPowerW = -9.8; battery.amperageA = -0.78; battery.timeRemainingMinutes = 312
        }
        for i in 0..<150 {
            let t = Double(i) / 149
            let ramp = scenario == "hot" ? 36 + 6.6 * pow(t, 1.3) : battery.temperatureC - 1.2 + 1.2 * t
            let wobble = sin(Double(i) / 6) * 0.25
            let charge = max(0, battery.chargingWatts * (scenario == "hot" ? min(1, 0.7 + t) : 1) + sin(Double(i) / 9) * 2)
            let system = max(3, battery.systemLoadW + sin(Double(i) / 4) * 3 + (i % 23 == 0 ? 8 : 0))
            history.append(ThermalSample(timestamp: now.addingTimeInterval(Double(i - 149) * 4),
                                         tempC: ramp + wobble, chargeW: charge, systemW: system))
        }
        let memory = MemoryTelemetry(totalBytes: 24 * 1_073_741_824, usedBytes: 17 * 1_073_741_824,
                                     swapUsedBytes: scenario == "hot" ? 6_800_000_000 : 1_200_000_000, swapTotalBytes: 8 * 1_073_741_824)
        let processes = [
            ProcessSample(pid: 101, name: "Xcode", cpuPercent: 64, memoryBytes: 3_400_000_000, bundlePath: "/Applications/Xcode.app", isUserApp: true),
            ProcessSample(pid: 102, name: "Safari", cpuPercent: 18.4, memoryBytes: 2_100_000_000, bundlePath: "/Applications/Safari.app", isUserApp: true),
            ProcessSample(pid: 103, name: "com.docker.backend", cpuPercent: 12.2, memoryBytes: 1_600_000_000, bundlePath: nil, isUserApp: false),
            ProcessSample(pid: 104, name: "WindowServer", cpuPercent: 7.5, memoryBytes: 410_000_000, bundlePath: nil, isUserApp: false),
        ]
        let containers = scenario == "battery" ? [] : [
            DockerContainer(id: "1", name: "supabase_db_acme", image: "supabase/postgres:15.8", status: "Up 3 hours", project: "acme"),
            DockerContainer(id: "2", name: "supabase_kong_acme", image: "kong:2.8.1", status: "Up 3 hours", project: "acme"),
            DockerContainer(id: "3", name: "supabase_studio_acme", image: "supabase/studio:latest", status: "Up 3 hours", project: "acme"),
            DockerContainer(id: "4", name: "redis", image: "redis:7-alpine", status: "Up 2 days", project: "cache"),
        ]
        monitor.applyPreview(battery: battery, memory: memory, processes: processes, containers: containers, history: history)
    }

    /// AppKit-backed controls (toggles, pickers, forms) don't draw in ImageRenderer,
    /// so render in a real off-screen window and capture it.
    static func renderWindow<V: View>(_ view: V, size: CGSize, to url: URL, settle: TimeInterval = 0.6) {
        let host = NSHostingView(rootView: view)
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: [.titled, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.appearance = NSApp.effectiveAppearance
        window.contentView = host
        window.setFrameOrigin(CGPoint(x: -10_000, y: -10_000))
        window.orderFrontRegardless()
        RunLoop.current.run(until: Date().addingTimeInterval(settle))
        host.layoutSubtreeIfNeeded()
        defer { window.orderOut(nil) }
        // Capturing your own window needs no Screen Recording permission.
        // CGWindowListCreateImage is hidden from the Swift SDK, so look it up.
        typealias CreateImage = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage") else { return }
        let createImage = unsafeBitCast(symbol, to: CreateImage.self)
        let includingWindow: UInt32 = 1 << 3, boundsIgnoreFraming: UInt32 = 1 << 0, bestResolution: UInt32 = 1 << 3
        guard let image = createImage(.null, includingWindow, UInt32(window.windowNumber),
                                      boundsIgnoreFraming | bestResolution)?.takeRetainedValue() else { return }
        try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: url)
    }
}
