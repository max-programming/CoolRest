import AppKit
import Observation
import Foundation

/// Separate state object for the menu bar label so it only redraws when the
/// displayed degree, wattage bucket, or alert state actually changes (avoids
/// unnecessary WindowServer constraint logs on macOS).
@MainActor
@Observable
final class MenuBarState {
    var roundedTempC: Int = 0
    var roundedWatts: Int = 0
    var isCharging: Bool = false
    var isFastCharging: Bool = false
    var level: ThermalLevel = .cool

    func update(battery: BatteryTelemetry, level: ThermalLevel) {
        let nextTemp = Int(battery.temperatureC.rounded())
        let watts = battery.isCharging ? Int(battery.chargingWatts.rounded()) : Int(battery.systemLoadW.rounded())
        if roundedTempC != nextTemp { roundedTempC = nextTemp }
        if roundedWatts != watts { roundedWatts = watts }
        if isCharging != battery.isCharging { isCharging = battery.isCharging }
        if isFastCharging != battery.isFastCharging { isFastCharging = battery.isFastCharging }
        if self.level != level { self.level = level }
    }
}

@MainActor
@Observable
final class ThermalMonitor {
    private(set) var battery: BatteryTelemetry = .empty
    private(set) var memory: MemoryTelemetry = .empty
    private(set) var gpuUtilization: Int = 0
    private(set) var uptime: TimeInterval = 0
    private(set) var topProcesses: [ProcessSample] = []
    private(set) var dockerContainers: [DockerContainer] = []
    private(set) var dockerStacks: [DockerStack] = []
    private(set) var history: [ThermalSample] = []
    private(set) var level: ThermalLevel = .cool
    private(set) var diagnosis: HeatDiagnosis = HeatDiagnosis(
        headline: "Checking sensors…",
        detail: "Reading battery & power telemetry",
        suggestedAction: nil,
        actionLabel: nil,
        isElevated: false
    )
    private(set) var isStoppingDocker = false
    private(set) var snoozedUntil: Date?

    @ObservationIgnored let menuBar = MenuBarState()
    /// Set by the snapshot renderer: freezes the sample data so renders are deterministic.
    @ObservationIgnored private(set) var isPreview = false

    /// True while the popover is visible (triggers faster process/Docker refreshes).
    var isPopoverOpen = false {
        didSet {
            if isPopoverOpen && !oldValue {
                refreshAllNow()
            }
        }
    }

    @ObservationIgnored private let processScanner = ProcessScanner()
    @ObservationIgnored private var timerTask: Task<Void, Never>?
    @ObservationIgnored private var tickCount = 0
    @ObservationIgnored private let maxHistoryCount = 150 // ~10 minutes at 4s intervals

    func start() {
        guard timerTask == nil, !isPreview else { return }
        AlertCenter.shared.onSnoozeRequested = { [weak self] in
            self?.snoozedUntil = AlertCenter.shared.snoozedUntil
        }
        refreshAllNow()
        timerTask = Task { [weak self] in
            while !Task.isCancelled {
                let interval = Preferences.currentScanInterval
                try? await Task.sleep(for: .seconds(interval))
                guard !Task.isCancelled, let self else { break }
                self.tick()
            }
        }
    }

    func stop() {
        timerTask?.cancel()
        timerTask = nil
    }

    func refreshAllNow() {
        guard !isPreview else { return }
        sampleFastTelemetry()
        topProcesses = processScanner.sampleTopProcesses(limit: 6)
        recomputeDiagnosis()
        refreshDocker()
    }

    private func tick() {
        tickCount += 1
        sampleFastTelemetry()

        // Scan processes & Docker every tick while popover is open, or every 3rd tick (~12s) in background
        if isPopoverOpen || tickCount % 3 == 0 {
            topProcesses = processScanner.sampleTopProcesses(limit: 6)
            refreshDocker()
        }
        recomputeDiagnosis()
        AlertCenter.shared.evaluate(battery: battery, diagnosis: diagnosis, level: level)
        snoozedUntil = AlertCenter.shared.snoozedUntil
    }

    private func sampleFastTelemetry() {
        let bat = IOKitReader.readBattery()
        let mem = IOKitReader.readMemory()
        let gpu = IOKitReader.readGPUUtilizationPercent()
        let up = IOKitReader.systemUptime()
        let lvl = bat.thermalLevel()

        battery = bat
        memory = mem
        gpuUtilization = gpu
        uptime = up
        level = lvl

        if bat.temperatureC > 5 {
            history.append(ThermalSample(
                timestamp: Date(),
                tempC: bat.temperatureC,
                chargeW: bat.chargingWatts,
                systemW: bat.systemLoadW
            ))
            if history.count > maxHistoryCount {
                history.removeFirst(history.count - maxHistoryCount)
            }
        }

        menuBar.update(battery: bat, level: lvl)
    }

    /// Loads a fixed scenario (for `--snapshot`) and stops live sampling.
    func applyPreview(
        battery: BatteryTelemetry,
        memory: MemoryTelemetry,
        processes: [ProcessSample],
        containers: [DockerContainer],
        history: [ThermalSample]
    ) {
        stop()
        isPreview = true
        self.battery = battery
        self.memory = memory
        self.topProcesses = processes
        self.dockerContainers = containers
        self.dockerStacks = DockerScanner.groupIntoStacks(containers)
        self.history = history
        self.gpuUtilization = 34
        self.uptime = 3 * 86_400 + 4 * 3_600
        self.level = battery.thermalLevel()
        menuBar.update(battery: battery, level: level)
        recomputeDiagnosis()
    }

    private func recomputeDiagnosis() {
        diagnosis = HeatDiagnosis.evaluate(
            battery: battery,
            memory: memory,
            dockerCount: dockerContainers.count,
            topProcess: topProcesses.first,
            level: level
        )
    }

    private func refreshDocker() {
        guard !isPreview else { return }
        Task { [weak self] in
            let containers = await DockerScanner.fetchRunningContainers()
            guard let self else { return }
            self.dockerContainers = containers
            self.dockerStacks = DockerScanner.groupIntoStacks(containers)
            self.recomputeDiagnosis()
        }
    }

    // MARK: - Actions

    func stopAllDocker() {
        let ids = dockerContainers.map(\.id)
        guard !ids.isEmpty, !isStoppingDocker else { return }
        isStoppingDocker = true
        Task { [weak self] in
            _ = await DockerScanner.stopContainers(ids: ids)
            guard let self else { return }
            self.isStoppingDocker = false
            self.refreshDocker()
        }
    }

    func stopDockerStack(_ stack: DockerStack) {
        let ids = stack.containers.map(\.id)
        guard !ids.isEmpty, !isStoppingDocker else { return }
        isStoppingDocker = true
        Task { [weak self] in
            _ = await DockerScanner.stopContainers(ids: ids)
            guard let self else { return }
            self.isStoppingDocker = false
            self.refreshDocker()
        }
    }

    func quitApp(pid: Int32) {
        guard let app = NSRunningApplication(processIdentifier: pid) else { return }
        app.terminate()
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(800))
            self?.refreshAllNow()
        }
    }

    func snoozeAlerts(minutes: Int = 30) {
        AlertCenter.shared.snooze(minutes: minutes)
        snoozedUntil = AlertCenter.shared.snoozedUntil
    }

    func clearSnooze() {
        AlertCenter.shared.clearSnooze()
        snoozedUntil = nil
    }

    func openBatterySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Battery-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    func openActivityMonitor() {
        let url = URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app")
        NSWorkspace.shared.open(url)
    }

    func performSuggestedAction() {
        guard let action = diagnosis.suggestedAction else { return }
        switch action {
        case .stopDocker:
            stopAllDocker()
        case .openBatterySettings:
            openBatterySettings()
        case .snooze:
            snoozeAlerts(minutes: 30)
        }
    }
}
