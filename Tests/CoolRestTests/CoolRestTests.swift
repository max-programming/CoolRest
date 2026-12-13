import Testing
@testable import CoolRest

@Suite("CoolRest Engine")
struct CoolRestTests {
    @Test("Live IOKit battery reading handles MacBook and desktop Macs gracefully")
    func liveIOKitBatteryReading() {
        let bat = IOKitReader.readBattery()
        if bat.hasBattery {
            #expect(bat.temperatureC > 10 && bat.temperatureC < 85)
            #expect(bat.chargePercent >= 0 && bat.chargePercent <= 100)
            #expect(bat.voltageV > 5 && bat.voltageV < 25)
            #expect(bat.systemLoadW >= 0 && bat.systemLoadW < 250)
        } else {
            // Desktop Macs and headless macOS CI runners have no battery sensor
            #expect(bat.temperatureC == 0)
            #expect(bat.chargingWatts == 0)
            let diag = HeatDiagnosis.evaluate(battery: bat, memory: .empty, dockerCount: 0, topProcess: nil, level: .cool)
            #expect(!diag.isElevated)
            #expect(diag.headline.contains("No battery"))
        }
    }

    @Test("Live memory telemetry returns sane values")
    func liveMemoryTelemetry() {
        let mem = IOKitReader.readMemory()
        #expect(mem.totalBytes >= 4_000_000_000)
        #expect(mem.usedBytes > 0 && mem.usedBytes <= mem.totalBytes)
        #expect(mem.usedFraction > 0 && mem.usedFraction <= 1.0)
    }

    @Test("Fast charging diagnosis flags palm rest heat")
    func fastChargingDiagnosisFlagsPalmRestHeat() {
        let hotCharging = BatteryTelemetry(
            temperatureC: 42.9,
            chargePercent: 67,
            isCharging: true,
            isExternalConnected: true,
            fullyCharged: false,
            voltageV: 12.5,
            amperageA: 7.2,
            systemPowerInW: 109.5,
            batteryPowerW: 90.6,
            systemLoadW: 18.8,
            adapterWatts: 140,
            adapterName: "140W USB-C Power Adapter",
            cycleCount: 156,
            healthPercent: 92,
            lifetimeAvgTempC: 29.4,
            lifetimeMaxTempC: 45,
            timeRemainingMinutes: 49
        )
        let level = hotCharging.thermalLevel(warmC: 38, hotC: 41)
        #expect(level == .hot)
        #expect(hotCharging.hasBattery)
        #expect(hotCharging.chargingWatts == 90.6)
        #expect(hotCharging.dischargingWatts == 0)

        let diag = HeatDiagnosis.evaluate(
            battery: hotCharging,
            memory: .empty,
            dockerCount: 17,
            topProcess: nil,
            level: level
        )
        #expect(diag.isElevated)
        #expect(diag.headline.contains("91W"))
        #expect(diag.suggestedAction == .stopDocker)
    }

    @Test("Discharging battery reports positive dischargingWatts and zero chargingWatts")
    func dischargingBatteryPowerMath() {
        var discharging = BatteryTelemetry.empty
        discharging.voltageV = 11.9
        discharging.temperatureC = 33.2
        discharging.batteryPowerW = -14.5
        discharging.systemLoadW = 14.5

        #expect(discharging.hasBattery)
        #expect(discharging.chargingWatts == 0)
        #expect(discharging.dischargingWatts == 14.5)
        #expect(discharging.flow == .battery)
        #expect(discharging.thermalLevel(warmC: 38, hotC: 41) == .cool)
    }

    @Test("Warm temperature with Docker containers recommends stopping Docker")
    func warmTemperatureWithDockerRecommendsStopping() {
        var warm = BatteryTelemetry.empty
        warm.voltageV = 12.1
        warm.temperatureC = 39.2
        warm.systemLoadW = 19.4
        warm.batteryPowerW = -19.4

        let diag = HeatDiagnosis.evaluate(
            battery: warm,
            memory: .empty,
            dockerCount: 6,
            topProcess: nil,
            level: warm.thermalLevel(warmC: 38, hotC: 41)
        )
        #expect(diag.isElevated)
        #expect(diag.suggestedAction == .stopDocker)
    }

    @Test("High system draw without Docker names top process culprit")
    func highSystemDrawNamesTopProcess() {
        var warm = BatteryTelemetry.empty
        warm.voltageV = 12.1
        warm.temperatureC = 39.5
        warm.systemLoadW = 24.0
        warm.batteryPowerW = -24.0

        let top = ProcessSample(pid: 42, name: "Xcode", cpuPercent: 185, memoryBytes: 4_000_000_000, bundlePath: nil, isUserApp: true)
        let diag = HeatDiagnosis.evaluate(
            battery: warm,
            memory: .empty,
            dockerCount: 0,
            topProcess: top,
            level: .warm
        )
        #expect(diag.isElevated)
        #expect(diag.detail.contains("Xcode"))
        #expect(diag.suggestedAction == .openBatterySettings)
    }

    @Test("High SSD swap surfaces informational notice even while cool")
    func highSwapSurfacesNoticeWhileCool() {
        var cool = BatteryTelemetry.empty
        cool.voltageV = 12.2
        cool.temperatureC = 31.0
        cool.systemLoadW = 8.0

        let mem = MemoryTelemetry(
            totalBytes: 24 * 1_073_741_824,
            usedBytes: 22 * 1_073_741_824,
            swapUsedBytes: 7_500_000_000,
            swapTotalBytes: 9_000_000_000
        )
        let diag = HeatDiagnosis.evaluate(battery: cool, memory: mem, dockerCount: 0, topProcess: nil, level: .cool)
        #expect(!diag.isElevated)
        #expect(diag.headline.contains("swap"))
    }

    @Test("Docker stack grouping separates multi-container and standalone stacks")
    func dockerStackGrouping() {
        let containers = [
            DockerContainer(id: "1", name: "supabase_db_acme-api", image: "pg", status: "Up", project: "acme-api"),
            DockerContainer(id: "2", name: "supabase_kong_acme-api", image: "kong", status: "Up", project: "acme-api"),
            DockerContainer(id: "3", name: "myapp-pg", image: "pg", status: "Up", project: "myapp")
        ]
        let stacks = DockerScanner.groupIntoStacks(containers)
        #expect(stacks.count == 2)
        #expect(stacks[0].name == "acme-api")
        #expect(stacks[0].containers.count == 2)
        #expect(stacks[1].name == "myapp")
    }

    @Test("Temperature formatting supports Celsius, Fahrenheit, and missing sensor")
    func temperatureFormatting() {
        #expect(Format.temperature(38.5, fahrenheit: false) == "38.5°C")
        #expect(Format.temperature(38.5, fahrenheit: true) == "101.3°F")
        #expect(Format.temperatureRounded(38.6, fahrenheit: false) == "39°")
        #expect(Format.temperatureRounded(0, fahrenheit: false) == "--°")
        #expect(Format.temperature(0, fahrenheit: false) == "--°C")
    }

    @Test("Power flow state uses a half-watt deadband")
    func powerFlowDeadband() {
        var b = BatteryTelemetry.empty
        b.isExternalConnected = true
        b.batteryPowerW = 27
        #expect(b.flow == .charging)
        b.batteryPowerW = 0.3
        #expect(b.flow == .bypass)
        b.batteryPowerW = -6
        #expect(b.flow == .assisting)
        b.isExternalConnected = false
        #expect(b.flow == .battery)
    }

    @Test("Menu bar glyph escalates from colon to bolt to warm and hot")
    func menuBarGlyphEscalation() {
        #expect(DotGlyph.status(level: .cool, isCharging: false, isFastCharging: false) == .colon)
        #expect(DotGlyph.status(level: .cool, isCharging: true, isFastCharging: false) == .bolt)
        #expect(DotGlyph.status(level: .cool, isCharging: true, isFastCharging: true) == .fastBolt)
        #expect(DotGlyph.status(level: .warm, isCharging: true, isFastCharging: true) == .warm)
        #expect(DotGlyph.status(level: .hot, isCharging: false, isFastCharging: false) == .hot)
        #expect(!DotGlyph.colon.isSignal && !DotGlyph.bolt.isSignal)
        #expect(DotGlyph.fastBolt.isSignal && DotGlyph.hot.isSignal)
    }
}
