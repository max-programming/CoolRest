import SwiftUI

struct OverviewView: View {
    let monitor: ThermalMonitor
    let openThermalDetail: () -> Void
    let openDockerStacks: () -> Void
    let openSettings: () -> Void

    @AppStorage(Preferences.useFahrenheit) private var useFahrenheit = false
    @AppStorage(Preferences.warmThresholdC) private var warmThresholdC = 38.0
    @State private var barFocus: PowerBarFocus?
    @State private var hoveredRow: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var battery: BatteryTelemetry { monitor.battery }
    private var showsDiagnosis: Bool { monitor.diagnosis.isElevated || battery.isFastCharging }

    var body: some View {
        VStack(spacing: 0) {
            summary
            SectionDivider()

            PowerFlowView(battery: battery, focus: barFocus)
                .padding(.horizontal, Theme.inset - 4)
                .padding(.vertical, 14)

            if showsDiagnosis {
                diagnosisBanner
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }

            SectionDivider()

            VStack(spacing: 0) {
                thermalsRow
                dockerRow
                memoryRow
            }
            .padding(6)

            if !monitor.topProcesses.isEmpty {
                SectionDivider()
                processesSection
            }

            SectionDivider()
            footer
        }
        .animation(Motion.resolve(Motion.page, reduceMotion: reduceMotion), value: showsDiagnosis)
    }

    // MARK: - Summary

    private var summary: some View {
        VStack(alignment: .leading, spacing: 10) {
            PageHeader(title: headerTitle)

            HStack(alignment: .center, spacing: 10) {
                let hero = heroReading
                Reading(number: hero.number, unit: hero.unit, color: heroColor)
                    .shimmer(barFocus == nil && battery.isFastCharging)

                Spacer(minLength: 8)

                VStack(alignment: .trailing, spacing: 5) {
                    HStack(spacing: 6) {
                        ThermalColonDots(level: monitor.level, isFastCharging: battery.isFastCharging, dot: 4, gap: 2.5)
                        Text(headerStatusText)
                            .font(Theme.captionMedium)
                            .foregroundStyle(statusTextColor)
                            .lineLimit(1)
                            .contentTransition(.opacity)
                    }
                    Sparkline(
                        values: monitor.history.map(\.tempC),
                        color: monitor.level == .cool ? Theme.text1.opacity(0.7) : Theme.thermalColor(for: monitor.level),
                        lineWidth: 1.4,
                        threshold: warmThresholdC,
                        minSpan: 4
                    )
                    .frame(width: 96, height: 18)
                    .help("Last 10 minutes · alert line at \(Format.temperature(warmThresholdC, fahrenheit: useFahrenheit))")
                }
            }

            PowerShareBar(battery: battery, focus: $barFocus)
                .frame(height: 16)
        }
        .padding(EdgeInsets(top: 12, leading: Theme.inset, bottom: 14, trailing: Theme.inset))
    }

    private var headerTitle: String {
        switch barFocus {
        case .charging: return "Battery charging"
        case .system: return "System load"
        case .headroom: return battery.isExternalConnected ? "Adapter headroom" : "Comfort envelope"
        case nil: return "CoolRest"
        }
    }

    private var heroReading: (number: String, unit: String) {
        switch barFocus {
        case .charging:
            return (String(format: "%.0f", battery.chargingWatts), "W")
        case .system:
            let w = battery.systemLoadW
            return (w >= 10 ? String(format: "%.0f", w) : String(format: "%.1f", w), "W")
        case .headroom:
            if battery.isExternalConnected, let cap = battery.adapterWatts {
                let rem = max(0, Double(cap) - battery.chargingWatts - battery.systemLoadW)
                return (String(format: "%.0f", rem), "W")
            }
            return (String(format: "%.0f", max(0, 45 - battery.systemLoadW)), "W")
        case nil:
            return Format.temperatureParts(battery.temperatureC, fahrenheit: useFahrenheit)
        }
    }

    private var heroColor: Color {
        switch barFocus {
        case .charging: return Theme.chargeColor(fast: battery.isFastCharging)
        case .system: return Theme.lavender
        case .headroom: return Theme.text1
        case nil: return monitor.level == .cool ? Theme.text1 : Theme.thermalColor(for: monitor.level)
        }
    }

    private var headerStatusText: String {
        switch barFocus {
        case .charging: return battery.isFastCharging ? "Fast charging" : "Gentle charge"
        case .system: return "CPU, GPU & display"
        case .headroom:
            if battery.isExternalConnected { return battery.adapterWatts.map { "of \($0) W adapter" } ?? "Adapter" }
            return "Before the palm rest warms"
        case nil:
            if battery.isFastCharging { return "\(monitor.level.label) · fast charging" }
            return "\(monitor.level.label) · \(battery.flow.label.lowercased())"
        }
    }

    private var statusTextColor: Color {
        if barFocus != nil { return Theme.text2 }
        if monitor.level == .hot { return Theme.red }
        if monitor.level == .warm || battery.isFastCharging { return Theme.amber }
        return Theme.text2
    }

    // MARK: - Diagnosis

    private var diagnosisBanner: some View {
        let accent: Color = monitor.level == .hot ? Theme.red : Theme.amber
        return HStack(alignment: .center, spacing: 12) {
            DotGridView(glyph: monitor.level == .cool ? .fastBolt : .flame, size: 18,
                        color: accent, unlitOpacity: 0.14)
            VStack(alignment: .leading, spacing: 2) {
                Text(monitor.diagnosis.headline)
                    .font(Theme.captionMedium)
                    .foregroundStyle(accent)
                    .lineLimit(1)
                Text(monitor.diagnosis.detail)
                    .font(Theme.caption)
                    .foregroundStyle(Theme.text2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 6)
            if let label = monitor.diagnosis.actionLabel {
                Button(label) { monitor.performSuggestedAction() }
                    .buttonStyle(PillButtonStyle(kind: monitor.level == .hot ? .destructive : .amber, compact: true))
                    .disabled(monitor.isStoppingDocker && monitor.diagnosis.suggestedAction == .stopDocker)
                    .fixedSize()
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(accent.opacity(0.09), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(accent.opacity(0.18), lineWidth: 0.5))
        .padding(.horizontal, 10)
        .padding(.bottom, 12)
    }

    // MARK: - Rows

    private func row<Leading: View, Trailing: View>(
        id: String,
        title: String,
        subtitle: String,
        subtitleColor: Color = Theme.text2,
        action: (() -> Void)?,
        @ViewBuilder leading: () -> Leading,
        @ViewBuilder trailing: (_ hovered: Bool) -> Trailing
    ) -> some View {
        let hovered = hoveredRow == id
        return HStack(spacing: 12) {
            leading().frame(width: 16)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(Theme.bodyMedium).foregroundStyle(Theme.text1)
                Text(subtitle).font(Theme.caption).foregroundStyle(subtitleColor).lineLimit(1)
            }
            Spacer(minLength: 6)
            trailing(hovered)
            if action != nil {
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(hovered ? Theme.text2 : Theme.text3)
                    .offset(x: hovered && !reduceMotion ? 2 : 0)
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 48)
        .hoverHighlight(hovered)
        .contentShape(Rectangle())
        .onHover { hovering in
            if hovering { hoveredRow = id } else if hoveredRow == id { hoveredRow = nil }
        }
        .onTapGesture { action?() }
        .animation(Motion.hover, value: hovered)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(action != nil ? .isButton : [])
    }

    private var thermalsRow: some View {
        row(id: "thermals", title: "Thermals & power", subtitle: thermalsSubline, action: openThermalDetail) {
            ThermalColonDots(level: monitor.level, isFastCharging: battery.isFastCharging, dot: 4, gap: 2.5)
        } trailing: { _ in
            Text(Format.temperature(battery.temperatureC, fahrenheit: useFahrenheit))
                .font(Theme.mono)
                .foregroundStyle(monitor.level == .cool ? Theme.text1.opacity(0.85) : Theme.thermalColor(for: monitor.level))
                .contentTransition(.numericText())
                .animation(Motion.reading, value: battery.temperatureC)
        }
    }

    private var thermalsSubline: String {
        var parts = ["\(battery.healthPercent)% health", "\(battery.cycleCount) cycles"]
        if let avg = battery.lifetimeAvgTempC { parts.append("avg \(Format.temperatureRounded(avg, fahrenheit: useFahrenheit))") }
        return parts.joined(separator: " · ")
    }

    private var dockerRow: some View {
        let count = monitor.dockerContainers.count
        let stacks = monitor.dockerStacks.count
        return row(
            id: "docker",
            title: "Docker",
            subtitle: count == 0 ? "No containers running"
                : "\(count) container\(count == 1 ? "" : "s") · \(stacks) stack\(stacks == 1 ? "" : "s")",
            subtitleColor: count > 0 ? Theme.text2 : Theme.text3,
            action: openDockerStacks
        ) {
            Image(systemName: "shippingbox")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(count > 0 ? Theme.amber : Theme.text3)
        } trailing: { hovered in
            if monitor.isStoppingDocker {
                HStack(spacing: 6) {
                    DotSpinner(size: 11, color: Theme.text2)
                    Text("Stopping").font(Theme.caption).foregroundStyle(Theme.text2)
                }
            } else if count > 0 && hovered {
                Button("Stop all") { monitor.stopAllDocker() }
                    .buttonStyle(PillButtonStyle(kind: .destructive, compact: true))
                    .transition(.opacity)
            } else {
                Text(count == 0 ? "Idle" : "\(count)")
                    .font(Theme.mono)
                    .foregroundStyle(count > 0 ? Theme.amber : Theme.text3)
            }
        }
    }

    private var memoryRow: some View {
        let swapHigh = monitor.memory.swapGB >= 5.0
        return row(
            id: "memory",
            title: "Memory & swap",
            subtitle: "Swap \(Format.bytes(monitor.memory.swapUsedBytes)) · GPU \(monitor.gpuUtilization)% · up \(Format.uptime(monitor.uptime))",
            subtitleColor: swapHigh ? Theme.amber : Theme.text2,
            action: nil
        ) {
            Image(systemName: "memorychip")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(swapHigh ? Theme.amber : Theme.slate)
        } trailing: { _ in
            HStack(spacing: 8) {
                MiniMeter(fraction: monitor.memory.usedFraction, color: swapHigh ? Theme.amber : Theme.slate)
                    .frame(width: 36, height: 4)
                Text(Format.bytes(monitor.memory.usedBytes))
                    .font(Theme.mono)
                    .foregroundStyle(Theme.text1.opacity(0.85))
            }
        }
    }

    // MARK: - Processes

    private var processesSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionLabel(title: "Active load", trailing: "CPU · RAM")
                .padding(.horizontal, Theme.inset)
                .padding(.top, 10)
                .padding(.bottom, 2)
            VStack(spacing: 0) {
                ForEach(monitor.topProcesses.prefix(4)) { proc in
                    processRow(proc)
                }
            }
            .padding(.horizontal, 6)
            .padding(.bottom, 6)
        }
    }

    private func processRow(_ proc: ProcessSample) -> some View {
        let key = "proc-\(proc.pid)"
        let hovered = hoveredRow == key
        let hotCPU = proc.cpuPercent >= 35
        return HStack(spacing: 10) {
            Group {
                if let path = proc.bundlePath {
                    Image(nsImage: AppIconCache.icon(for: path)).resizable()
                } else {
                    Image(systemName: "terminal").font(.system(size: 11)).foregroundStyle(Theme.text3)
                }
            }
            .frame(width: 16, height: 16)

            Text(proc.name)
                .font(Theme.body)
                .foregroundStyle(Theme.text1)
                .lineLimit(1)

            Spacer(minLength: 6)

            if hovered && proc.isUserApp {
                Button("Quit") { monitor.quitApp(pid: proc.pid) }
                    .buttonStyle(PillButtonStyle(kind: .destructive, compact: true))
                    .help("Quit \(proc.name) (it can save first)")
                    .transition(.opacity)
            }
            Text(Format.percent(proc.cpuPercent))
                .font(Theme.monoCaption)
                .foregroundStyle(hotCPU ? Theme.amber : Theme.text2)
                .frame(minWidth: 38, alignment: .trailing)
                .contentTransition(.numericText())
            Text(Format.bytes(proc.memoryBytes))
                .font(Theme.monoCaption)
                .foregroundStyle(Theme.text3)
                .frame(minWidth: 50, alignment: .trailing)
        }
        .padding(.horizontal, 10)
        .frame(height: 32)
        .hoverHighlight(hovered, radius: 8)
        .contentShape(Rectangle())
        .onHover { hovering in
            if hovering { hoveredRow = key } else if hoveredRow == key { hoveredRow = nil }
        }
        .animation(Motion.hover, value: hovered)
    }

    // MARK: - Footer

    private var footer: some View {
        HStack(spacing: 8) {
            if let until = monitor.snoozedUntil, until > Date() {
                Button { monitor.clearSnooze() } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "bell.slash.fill").font(.system(size: 10, weight: .medium))
                        Text("Snoozed until \(until.formatted(date: .omitted, time: .shortened))")
                    }
                }
                .buttonStyle(PillButtonStyle(kind: .amber))
                .help("Resume thermal alerts")
            } else {
                Button { monitor.snoozeAlerts(minutes: 30) } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "bell.slash").font(.system(size: 11, weight: .medium))
                        Text("Snooze 30m")
                    }
                }
                .buttonStyle(PillButtonStyle())
                .help("Pause thermal notifications for 30 minutes")
            }

            Spacer()

            IconButton(systemName: "leaf", help: "Battery Settings · Low Power Mode") {
                monitor.openBatterySettings()
            }
            IconButton(systemName: "waveform.path.ecg", help: "Open Activity Monitor") {
                monitor.openActivityMonitor()
            }
            IconButton(systemName: "gearshape", help: "Settings (⌘,)") { openSettings() }
                .keyboardShortcut(",", modifiers: .command)
        }
        .padding(12)
    }
}

/// Thin capsule meter for a 0…1 fraction.
struct MiniMeter: View {
    let fraction: Double
    var color: Color = Theme.text1

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.barTrack)
                Capsule().fill(color).frame(width: max(2, geometry.size.width * CGFloat(min(1, max(0, fraction)))))
            }
        }
        .animation(Motion.reading, value: fraction)
        .accessibilityHidden(true)
    }
}
