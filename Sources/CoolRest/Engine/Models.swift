import Foundation

enum ThermalLevel: Int, Comparable, Sendable {
    case cool = 0
    case warm = 1
    case hot = 2

    static func < (lhs: ThermalLevel, rhs: ThermalLevel) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    var label: String {
        switch self {
        case .cool: return "Cool"
        case .warm: return "Warm"
        case .hot: return "Hot"
        }
    }
}

struct BatteryTelemetry: Equatable, Sendable {
    var temperatureC: Double
    var chargePercent: Int
    var isCharging: Bool
    var isExternalConnected: Bool
    var fullyCharged: Bool
    var voltageV: Double
    var amperageA: Double
    var systemPowerInW: Double
    var batteryPowerW: Double   // positive when charging, negative when discharging
    var systemLoadW: Double
    var adapterWatts: Int?
    var adapterName: String?
    var cycleCount: Int
    var healthPercent: Int
    var lifetimeAvgTempC: Double?
    var lifetimeMaxTempC: Double?
    var timeRemainingMinutes: Int?
    /// Negotiated adapter voltage and current (USB-PD), when plugged in.
    var adapterVoltageV: Double? = nil
    var adapterCurrentA: Double? = nil
    var adapterManufacturer: String? = nil
    /// macOS is holding the charge (Optimized Charging / charge limit), so wall power bypasses the battery.
    var isChargeHeld: Bool = false

    /// False on desktop Macs (Mac mini, Mac Studio, iMac) or headless CI runners without a battery.
    var hasBattery: Bool {
        voltageV > 0 || temperatureC > 0 || cycleCount > 0
    }

    /// Watts actively flowing into the battery (0 when discharging or full).
    var chargingWatts: Double {
        max(0, batteryPowerW)
    }

    /// Watts drawn from the battery when unplugged (0 when charging).
    var dischargingWatts: Double {
        max(0, -batteryPowerW)
    }

    /// Which way power is moving, with a ±0.5 W deadband so idle noise doesn't flicker the diagram.
    var flow: PowerFlow {
        let deadband = 0.5
        if isExternalConnected {
            if batteryPowerW > deadband { return .charging }
            if batteryPowerW < -deadband { return .assisting }
            return .bypass
        }
        return .battery
    }

    var isFastCharging: Bool {
        isCharging && chargingWatts >= Preferences.currentFastChargeW
    }

    func thermalLevel(warmC: Double = Preferences.currentWarmC, hotC: Double = Preferences.currentHotC) -> ThermalLevel {
        if temperatureC >= hotC { return .hot }
        if temperatureC >= warmC { return .warm }
        return .cool
    }

    static let empty = BatteryTelemetry(
        temperatureC: 0,
        chargePercent: 0,
        isCharging: false,
        isExternalConnected: false,
        fullyCharged: false,
        voltageV: 0,
        amperageA: 0,
        systemPowerInW: 0,
        batteryPowerW: 0,
        systemLoadW: 0,
        adapterWatts: nil,
        adapterName: nil,
        cycleCount: 0,
        healthPercent: 100,
        lifetimeAvgTempC: nil,
        lifetimeMaxTempC: nil,
        timeRemainingMinutes: nil
    )
}

/// Where power is going right now.
enum PowerFlow: Equatable, Sendable {
    /// Plugged in, wall feeds the Mac and the battery.
    case charging
    /// Plugged in, battery idle (full or held): wall feeds only the Mac.
    case bypass
    /// Plugged in, but the load exceeds the adapter, so the battery helps.
    case assisting
    /// Unplugged.
    case battery

    var label: String {
        switch self {
        case .charging: return "Charging"
        case .bypass: return "Battery bypassed"
        case .assisting: return "Charger + battery"
        case .battery: return "On battery"
        }
    }
}

struct MemoryTelemetry: Equatable, Sendable {
    var totalBytes: UInt64
    var usedBytes: UInt64
    var swapUsedBytes: UInt64
    var swapTotalBytes: UInt64

    var swapGB: Double {
        Double(swapUsedBytes) / 1_073_741_824
    }

    var usedFraction: Double {
        guard totalBytes > 0 else { return 0 }
        return min(1, Double(usedBytes) / Double(totalBytes))
    }

    static let empty = MemoryTelemetry(totalBytes: 0, usedBytes: 0, swapUsedBytes: 0, swapTotalBytes: 0)
}

struct ProcessSample: Identifiable, Equatable, Sendable {
    let pid: Int32
    let name: String
    let cpuPercent: Double
    let memoryBytes: UInt64
    let bundlePath: String?
    let isUserApp: Bool

    var id: Int32 { pid }
}

struct DockerContainer: Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let image: String
    let status: String
    let project: String
}

struct DockerStack: Identifiable, Equatable, Sendable {
    let name: String
    let containers: [DockerContainer]

    var id: String { name }
}

struct ThermalSample: Identifiable, Equatable, Sendable {
    let timestamp: Date
    let tempC: Double
    let chargeW: Double
    let systemW: Double

    var id: TimeInterval { timestamp.timeIntervalSinceReferenceDate }
}

enum HeatAction: Equatable, Sendable {
    case stopDocker
    case openBatterySettings
    case snooze
}

struct HeatDiagnosis: Equatable, Sendable {
    let headline: String
    let detail: String
    let suggestedAction: HeatAction?
    let actionLabel: String?
    let isElevated: Bool

    static func evaluate(
        battery: BatteryTelemetry,
        memory: MemoryTelemetry,
        dockerCount: Int,
        topProcess: ProcessSample?,
        level: ThermalLevel
    ) -> HeatDiagnosis {
        if !battery.hasBattery {
            return HeatDiagnosis(
                headline: "No battery sensor detected",
                detail: "CoolRest monitors MacBook battery temperature under the palm rest. Desktop Macs don't expose a battery sensor.",
                suggestedAction: nil,
                actionLabel: nil,
                isElevated: false
            )
        }

        let fastCharge = battery.isCharging && battery.chargingWatts >= 45
        let adapterText = battery.adapterWatts.map { "\($0)W charger" } ?? "charger"

        if level >= .warm && fastCharge {
            return HeatDiagnosis(
                headline: level == .hot
                    ? "Palm rest hot from \(Int(battery.chargingWatts.rounded()))W fast charging"
                    : "Fast charging is warming the palm rest",
                detail: "Your \(adapterText) is pushing \(Int(battery.chargingWatts.rounded())) W into the battery right under your wrists. Unplug for 10 min or use a 35–67W charger.",
                suggestedAction: dockerCount > 0 ? .stopDocker : .openBatterySettings,
                actionLabel: dockerCount > 0 ? "Stop \(dockerCount) Docker" : "Battery Settings",
                isElevated: true
            )
        }

        if level >= .warm && dockerCount >= 3 {
            return HeatDiagnosis(
                headline: "Palm rest \(level == .hot ? "hot" : "warm") · \(dockerCount) Docker containers running",
                detail: "System draw is \(String(format: "%.1f", battery.systemLoadW)) W with Docker active. Stopping idle stacks cools the chassis faster.",
                suggestedAction: .stopDocker,
                actionLabel: "Stop Docker",
                isElevated: true
            )
        }

        if level >= .warm && battery.systemLoadW >= 18 {
            let culprit = topProcess.map { "\($0.name) (\(Int($0.cpuPercent.rounded()))% CPU)" } ?? "background load"
            return HeatDiagnosis(
                headline: "High system draw (\(String(format: "%.0f", battery.systemLoadW)) W)",
                detail: "Led by \(culprit). Enable Low Power Mode or close heavy tabs to drop temperature.",
                suggestedAction: .openBatterySettings,
                actionLabel: "Low Power Mode",
                isElevated: true
            )
        }

        if level >= .warm {
            return HeatDiagnosis(
                headline: battery.isCharging ? "Battery cooling slowly while charging" : "Cooling down on battery",
                detail: battery.isCharging
                    ? "Unplugging briefly or letting it pass 80% will drop palm-rest temperature."
                    : "Unplugged and drawing \(String(format: "%.1f", battery.systemLoadW)) W. Temperature should settle below 35°C shortly.",
                suggestedAction: .snooze,
                actionLabel: "Snooze 30m",
                isElevated: true
            )
        }

        if fastCharge {
            return HeatDiagnosis(
                headline: "Fast charging at \(Int(battery.chargingWatts.rounded())) W",
                detail: "Still cool now, though 60W+ charging usually warms the palm rest above 38°C within 10–15 minutes.",
                suggestedAction: nil,
                actionLabel: nil,
                isElevated: false
            )
        }

        if memory.swapGB >= 6.0 {
            return HeatDiagnosis(
                headline: "High SSD swap (\(String(format: "%.1f", memory.swapGB)) GB)",
                detail: "Heavy swap activity adds steady warmth. Restarting long-running apps or rebooting clears it.",
                suggestedAction: nil,
                actionLabel: nil,
                isElevated: false
            )
        }

        return HeatDiagnosis(
            headline: "Running cool",
            detail: battery.isExternalConnected
                ? "On wall power · \(String(format: "%.1f", battery.systemLoadW)) W system draw"
                : "On battery · \(String(format: "%.1f", battery.systemLoadW)) W draw",
            suggestedAction: nil,
            actionLabel: nil,
            isElevated: false
        )
    }
}
