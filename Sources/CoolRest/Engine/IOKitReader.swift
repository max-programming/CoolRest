import Darwin
import Foundation
import IOKit
import IOKit.ps

enum IOKitReader {
    /// Reads battery temperature, power telemetry, adapter wattage, and health directly from IOKit.
    /// Zero subprocesses — safe to run every few seconds with ~0% CPU overhead.
    static func readBattery() -> BatteryTelemetry {
        var smartBattery: [String: Any] = [:]
        var batteryPack: [String: Any] = [:]

        if let dict = firstServiceProperties(matching: "AppleSmartBattery") {
            smartBattery = dict
        }
        if let dict = firstServiceProperties(matching: "AppleSmartBatteryPack") {
            batteryPack = dict
        }

        let packData = batteryPack["BatteryData"] as? [String: Any] ?? [:]
        let smartData = smartBattery["BatteryData"] as? [String: Any] ?? [:]
        let powerTelemetry = smartBattery["PowerTelemetryData"] as? [String: Any] ?? [:]
        let adapterDetails = smartBattery["AdapterDetails"] as? [String: Any] ?? [:]
        let lifetimeData = (packData["LifetimeData"] as? [String: Any])
            ?? (smartData["LifetimeData"] as? [String: Any])
            ?? [:]

        // Temperature: AppleSmartBatteryPack.BatteryData.Temperature (macOS 27 / M5 Pro)
        // or AppleSmartBattery.Temperature / VirtualTemperature (older Apple Silicon).
        let rawTemp = intValue(packData["Temperature"])
            ?? intValue(packData["VirtualTemperature"])
            ?? intValue(smartBattery["Temperature"])
            ?? intValue(smartData["Temperature"])
            ?? intValue(smartBattery["VirtualTemperature"])
            ?? 0

        let tempC: Double
        if rawTemp > 1000 {
            // Standard centidegrees Celsius (e.g. 3709 -> 37.09 °C)
            tempC = Double(rawTemp) / 100.0
        } else if rawTemp > 100 {
            tempC = Double(rawTemp) / 10.0
        } else {
            tempC = Double(rawTemp)
        }

        let chargePercent = intValue(smartBattery["CurrentCapacity"])
            ?? intValue(packData["CurrentCapacity"])
            ?? 0
        let isCharging = boolValue(smartBattery["IsCharging"])
        let isExternalConnected = boolValue(smartBattery["ExternalConnected"])
        let fullyCharged = boolValue(smartBattery["FullyCharged"])

        let voltageMv = intValue(smartBattery["Voltage"]) ?? intValue(packData["Voltage"]) ?? 0
        let rawAmp = signedInt64(smartBattery["InstantAmperage"])
            ?? signedInt64(smartBattery["Amperage"])
            ?? signedInt64(packData["InstantAmperage"])
            ?? 0

        let voltageV = Double(voltageMv) / 1000.0
        let amperageA = Double(rawAmp) / 1000.0

        let systemPowerInMw = signedInt64(powerTelemetry["SystemPowerIn"]) ?? 0
        let systemLoadMw = signedInt64(powerTelemetry["SystemLoad"]) ?? 0
        let batteryPowerMw = signedInt64(powerTelemetry["BatteryPower"])
            ?? signedInt64(smartData["BatteryPower"])
            ?? Int64((voltageV * amperageA * 1000.0).rounded())

        let systemPowerInW = max(0, Double(systemPowerInMw) / 1000.0)
        let batteryPowerW = Double(batteryPowerMw) / 1000.0
        let systemLoadW: Double
        if systemLoadMw > 0 {
            systemLoadW = Double(systemLoadMw) / 1000.0
        } else if isExternalConnected {
            systemLoadW = max(0, systemPowerInW - max(0, batteryPowerW))
        } else {
            systemLoadW = abs(batteryPowerW)
        }

        let adapterWatts = intValue(adapterDetails["Watts"])
        let adapterName = (adapterDetails["Name"] as? String) ?? (adapterDetails["Description"] as? String)
        let adapterVoltageV = intValue(adapterDetails["AdapterVoltage"]).flatMap { $0 > 0 ? Double($0) / 1000.0 : nil }
        let adapterCurrentA = intValue(adapterDetails["Current"]).flatMap { $0 > 0 ? Double($0) / 1000.0 : nil }
        let adapterManufacturer = adapterDetails["Manufacturer"] as? String
        let chargerData = smartBattery["ChargerData"] as? [String: Any] ?? [:]
        let notChargingReason = intValue(chargerData["NotChargingReason"]) ?? 0
        // Bit 24 marks a charge held at the limit (Optimized Charging / charge cap).
        let isChargeHeld = isExternalConnected && !isCharging && !fullyCharged && (notChargingReason & (1 << 24)) != 0

        let cycleCount = intValue(smartBattery["CycleCount"]) ?? intValue(packData["CycleCount"]) ?? 0
        let designCap = intValue(smartData["DesignCapacity"]) ?? intValue(packData["DesignCapacity"]) ?? 0
        let rawMaxCap = intValue(smartData["AppleRawMaxCapacity"]) ?? intValue(packData["AppleRawMaxCapacity"]) ?? 0
        let healthPercent: Int
        if designCap > 0 && rawMaxCap > 0 {
            healthPercent = min(100, max(1, Int((Double(rawMaxCap) / Double(designCap) * 100.0).rounded())))
        } else {
            healthPercent = 100
        }

        let lifetimeAvgTempC: Double? = intValue(lifetimeData["AverageTemperature"]).map { raw in
            raw > 100 ? Double(raw) / 10.0 : Double(raw)
        }
        let lifetimeMaxTempC: Double? = intValue(lifetimeData["MaximumTemperature"]).map { raw in
            raw > 100 ? Double(raw) / 10.0 : Double(raw)
        }

        let timeRemaining = readPowerSourceTimeRemaining()

        return BatteryTelemetry(
            temperatureC: tempC,
            chargePercent: chargePercent,
            isCharging: isCharging,
            isExternalConnected: isExternalConnected,
            fullyCharged: fullyCharged,
            voltageV: voltageV,
            amperageA: amperageA,
            systemPowerInW: systemPowerInW,
            batteryPowerW: batteryPowerW,
            systemLoadW: systemLoadW,
            adapterWatts: isExternalConnected ? adapterWatts : nil,
            adapterName: isExternalConnected ? adapterName : nil,
            cycleCount: cycleCount,
            healthPercent: healthPercent,
            lifetimeAvgTempC: lifetimeAvgTempC,
            lifetimeMaxTempC: lifetimeMaxTempC,
            timeRemainingMinutes: timeRemaining,
            adapterVoltageV: isExternalConnected ? adapterVoltageV : nil,
            adapterCurrentA: isExternalConnected ? adapterCurrentA : nil,
            adapterManufacturer: isExternalConnected ? adapterManufacturer : nil,
            isChargeHeld: isChargeHeld
        )
    }

    static func readMemory() -> MemoryTelemetry {
        let total = ProcessInfo.processInfo.physicalMemory

        var vmStat = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        var used: UInt64 = 0
        let host = mach_host_self()
        let kr = withUnsafeMutablePointer(to: &vmStat) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                host_statistics64(host, HOST_VM_INFO64, intPtr, &count)
            }
        }
        if kr == KERN_SUCCESS {
            var vmPageSize: vm_size_t = 0
            host_page_size(host, &vmPageSize)
            let pageSize = UInt64(vmPageSize > 0 ? vmPageSize : 16384)
            // Activity Monitor "Memory Used" = App Memory (internal - purgeable) + Wired + Compressed
            let activeInternal = UInt64(max(0, Int64(vmStat.internal_page_count) - Int64(vmStat.purgeable_count)))
            let wired = UInt64(vmStat.wire_count)
            let compressed = UInt64(vmStat.compressor_page_count)
            used = (activeInternal + wired + compressed) * pageSize
        }

        var swap = xsw_usage()
        var swapSize = MemoryLayout<xsw_usage>.size
        var swapUsed: UInt64 = 0
        var swapTotal: UInt64 = 0
        if sysctlbyname("vm.swapusage", &swap, &swapSize, nil, 0) == 0 {
            swapUsed = swap.xsu_used
            swapTotal = swap.xsu_total
        }

        return MemoryTelemetry(
            totalBytes: total,
            usedBytes: min(used, total),
            swapUsedBytes: swapUsed,
            swapTotalBytes: swapTotal
        )
    }

    static func readGPUUtilizationPercent() -> Int {
        guard let matching = IOServiceMatching("IOAccelerator") else { return 0 }
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else {
            return 0
        }
        defer { IOObjectRelease(iterator) }

        var maxUtil = 0
        var service = IOIteratorNext(iterator)
        while service != 0 {
            var props: Unmanaged<CFMutableDictionary>?
            if IORegistryEntryCreateCFProperties(service, &props, kCFAllocatorDefault, 0) == KERN_SUCCESS,
               let dict = props?.takeRetainedValue() as? [String: Any],
               let stats = dict["PerformanceStatistics"] as? [String: Any] {
                if let util = intValue(stats["Device Utilization %"]) {
                    maxUtil = max(maxUtil, util)
                }
            }
            IOObjectRelease(service)
            service = IOIteratorNext(iterator)
        }
        return maxUtil
    }

    static func systemUptime() -> TimeInterval {
        ProcessInfo.processInfo.systemUptime
    }

    // MARK: - Helpers

    private static func firstServiceProperties(matching className: String) -> [String: Any]? {
        guard let matching = IOServiceMatching(className) else { return nil }
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else {
            return nil
        }
        defer { IOObjectRelease(iterator) }

        let service = IOIteratorNext(iterator)
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }

        var props: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(service, &props, kCFAllocatorDefault, 0) == KERN_SUCCESS,
              let dict = props?.takeRetainedValue() as? [String: Any] else {
            return nil
        }
        return dict
    }

    private static func readPowerSourceTimeRemaining() -> Int? {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] else {
            return nil
        }
        for ps in list {
            guard let desc = IOPSGetPowerSourceDescription(blob, ps)?.takeUnretainedValue() as? [String: Any] else {
                continue
            }
            if let toFull = desc[kIOPSTimeToFullChargeKey] as? Int, toFull > 0, toFull < 6000 {
                return toFull
            }
            if let toEmpty = desc[kIOPSTimeToEmptyKey] as? Int, toEmpty > 0, toEmpty < 6000 {
                return toEmpty
            }
        }
        return nil
    }

    private static func intValue(_ any: Any?) -> Int? {
        if let n = any as? Int { return n }
        if let n = any as? Int64 { return Int(n) }
        if let n = any as? UInt64 { return Int(bitPattern: UInt(truncatingIfNeeded: n)) }
        if let n = any as? NSNumber { return n.intValue }
        return nil
    }

    private static func signedInt64(_ any: Any?) -> Int64? {
        if let n = any as? Int64 { return n }
        if let n = any as? UInt64 { return Int64(bitPattern: n) }
        if let n = any as? Int { return Int64(n) }
        if let n = any as? NSNumber { return n.int64Value }
        return nil
    }

    private static func boolValue(_ any: Any?) -> Bool {
        if let b = any as? Bool { return b }
        if let n = any as? NSNumber { return n.boolValue }
        return false
    }
}
