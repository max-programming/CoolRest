import Charts
import SwiftUI

struct ThermalDetailView: View {
    let monitor: ThermalMonitor
    let back: () -> Void

    @AppStorage(Preferences.useFahrenheit) private var useFahrenheit = false
    @AppStorage(Preferences.warmThresholdC) private var warmThresholdC = 38.0
    @AppStorage(Preferences.hotThresholdC) private var hotThresholdC = 41.0
    @AppStorage("detail.specsExpanded") private var specsExpanded = false
    /// Shared between both charts so hovering one scrubs the other.
    @State private var hoverTime: Date?

    private var battery: BatteryTelemetry { monitor.battery }

    var body: some View {
        VStack(spacing: 0) {
            header
            SectionDivider()
            VStack(spacing: 18) {
                TemperatureChart(history: monitor.history, current: battery.temperatureC, level: monitor.level,
                                 warmC: warmThresholdC, hotC: hotThresholdC, fahrenheit: useFahrenheit,
                                 hoverTime: $hoverTime)
                PowerChart(history: monitor.history, battery: battery, hoverTime: $hoverTime)
            }
            .padding(EdgeInsets(top: 14, leading: Theme.inset, bottom: 16, trailing: Theme.inset))
            SectionDivider()
            specs
        }
    }

    // MARK: - Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            PageHeader(title: "Thermals & power", back: back)
            HStack(alignment: .center) {
                HStack(spacing: 8) {
                    ThermalColonDots(level: monitor.level, isFastCharging: battery.isFastCharging, dot: 6, gap: 6)
                    let parts = Format.temperatureParts(battery.temperatureC, fahrenheit: useFahrenheit)
                    Reading(number: parts.number, unit: parts.unit,
                            color: monitor.level == .cool ? Theme.text1 : Theme.thermalColor(for: monitor.level))
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 3) {
                    Text(monitor.level == .cool ? "Comfortable" : monitor.level == .warm ? "Warm palm rest" : "Hot palm rest")
                        .font(Theme.bodyMedium)
                        .foregroundStyle(monitor.level == .cool ? Theme.text1 : Theme.thermalColor(for: monitor.level))
                    Text(battery.flow.label)
                        .font(Theme.caption)
                        .foregroundStyle(Theme.text3)
                }
            }
        }
        .padding(EdgeInsets(top: 12, leading: Theme.inset, bottom: 16, trailing: Theme.inset))
    }

    // MARK: - Specs

    private var specs: some View {
        VStack(alignment: .leading, spacing: 0) {
            InfoRow(label: "Adapter") {
                Text(adapterText).font(Theme.body).foregroundStyle(Theme.text1)
            }
            InfoRow(label: "Battery") {
                Text(batteryText).font(Theme.mono).foregroundStyle(battery.flow == .charging ? Theme.chargeColor(fast: battery.isFastCharging) : Theme.text1)
            }
            InfoRow(label: "Health") {
                HStack(spacing: 8) {
                    MiniMeter(fraction: Double(battery.healthPercent) / 100,
                              color: battery.healthPercent >= 80 ? Theme.text1.opacity(0.7) : Theme.amber)
                        .frame(width: 44, height: 4)
                    Text("\(battery.healthPercent)% · \(battery.cycleCount) cycles").font(Theme.mono).foregroundStyle(Theme.text1)
                }
            }
            if specsExpanded {
                Group {
                    InfoRow(label: "Wall input") { mono(Format.watts(battery.systemPowerInW)) }
                    if let v = battery.adapterVoltageV, let a = battery.adapterCurrentA {
                        InfoRow(label: "Negotiated") { mono(String(format: "%.1f V · %.2f A", v, a)) }
                    }
                    InfoRow(label: "Pack") { mono(String(format: "%.2f V · %+.2f A", battery.voltageV, battery.amperageA)) }
                    if let avg = battery.lifetimeAvgTempC, let maxT = battery.lifetimeMaxTempC {
                        InfoRow(label: "Lifetime") {
                            mono("avg \(Format.temperature(avg, fahrenheit: useFahrenheit)) · max \(Format.temperature(maxT, fahrenheit: useFahrenheit))")
                        }
                    }
                    InfoRow(label: "Uptime") { mono(Format.uptime(monitor.uptime)) }
                }
                .transition(.opacity)
            }
            HStack(spacing: 12) {
                Spacer().frame(width: 84)
                Disclosure(title: specsExpanded ? "Less" : "More details", expanded: specsExpanded) {
                    withAnimation(Motion.expand) { specsExpanded.toggle() }
                }
            }
            .frame(height: 28)
        }
        .padding(.horizontal, Theme.inset)
        .padding(.vertical, 8)
    }

    private func mono(_ text: String) -> some View {
        Text(text).font(Theme.mono).foregroundStyle(Theme.text1)
    }

    private var adapterText: String {
        guard battery.isExternalConnected else { return "Unplugged" }
        let name = battery.adapterName ?? "USB-C adapter"
        if let watts = battery.adapterWatts, !name.contains("\(watts)") { return "\(watts) W · \(name)" }
        return name
    }

    private var batteryText: String {
        switch battery.flow {
        case .charging: return "+\(Format.watts(battery.chargingWatts)) · \(battery.chargePercent)%"
        case .bypass: return "Idle · \(battery.chargePercent)%\(battery.isChargeHeld ? " · held by macOS" : "")"
        case .assisting, .battery:
            let rem = battery.timeRemainingMinutes.map { " · \(Format.minutes($0)) left" } ?? ""
            return "−\(Format.watts(battery.dischargingWatts)) · \(battery.chargePercent)%\(rem)"
        }
    }
}

// MARK: - Charts

private struct TemperatureChart: View {
    let history: [ThermalSample]
    let current: Double
    let level: ThermalLevel
    let warmC: Double
    let hotC: Double
    let fahrenheit: Bool
    @Binding var hoverTime: Date?

    var body: some View {
        let hovered = ChartHover.sample(in: history, near: hoverTime)
        let temps = history.map(\.tempC)
        let low = min(temps.min() ?? current, warmC) - 2
        let high = max(temps.max() ?? current, hotC) + 1
        let lineColor = level == .cool ? Theme.text1.opacity(0.9) : Theme.thermalColor(for: level)
        VStack(alignment: .leading, spacing: 10) {
            ChartTitle(title: "Palm rest",
                       value: Format.temperature(hovered?.tempC ?? current, fahrenheit: fahrenheit),
                       time: hovered?.timestamp, span: history)
            Chart {
                RuleMark(y: .value("Warm", warmC))
                    .foregroundStyle(Theme.amber.opacity(0.6))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                RuleMark(y: .value("Hot", hotC))
                    .foregroundStyle(Theme.red.opacity(0.55))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                ForEach(history) { sample in
                    AreaMark(x: .value("Time", sample.timestamp),
                             yStart: .value("Base", low),
                             yEnd: .value("°C", sample.tempC))
                        .foregroundStyle(LinearGradient(colors: [lineColor.opacity(0.16), lineColor.opacity(0)],
                                                        startPoint: .top, endPoint: .bottom))
                        .interpolationMethod(.monotone)
                    LineMark(x: .value("Time", sample.timestamp), y: .value("°C", sample.tempC))
                        .foregroundStyle(lineColor)
                        .lineStyle(StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                        .interpolationMethod(.monotone)
                }
                if let hovered {
                    RuleMark(x: .value("Time", hovered.timestamp))
                        .foregroundStyle(Theme.text1.opacity(0.25))
                    PointMark(x: .value("Time", hovered.timestamp), y: .value("°C", hovered.tempC))
                        .foregroundStyle(lineColor)
                        .symbolSize(30)
                } else if let last = history.last {
                    PointMark(x: .value("Time", last.timestamp), y: .value("°C", last.tempC))
                        .foregroundStyle(lineColor)
                        .symbolSize(24)
                }
            }
            .chartYScale(domain: low...high)
            .chartXAxis(.hidden)
            .chartYAxis {
                AxisMarks(position: .leading, values: [warmC, hotC]) { value in
                    AxisValueLabel {
                        if let c = value.as(Double.self) {
                            Text(Format.temperatureRounded(c, fahrenheit: fahrenheit))
                                .font(Theme.monoCaption)
                                .foregroundStyle(c >= hotC ? Theme.red.opacity(0.85) : Theme.amber.opacity(0.85))
                        }
                    }
                }
            }
            .chartPlotStyle(content: ChartHover.plotStyle)
            .chartOverlay { proxy in ChartHover.overlay(proxy: proxy, hoverTime: $hoverTime) }
            .frame(height: ChartHover.height)
            .environment(\.layoutDirection, .leftToRight)
        }
    }
}

private struct PowerChart: View {
    let history: [ThermalSample]
    let battery: BatteryTelemetry
    @Binding var hoverTime: Date?

    var body: some View {
        let hovered = ChartHover.sample(in: history, near: hoverTime)
        let top = max(10, (history.map { $0.systemW + $0.chargeW }.max() ?? 0) * 1.15)
        let charge = Theme.chargeColor(fast: battery.isFastCharging)
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("Power").font(Theme.body).foregroundStyle(Theme.text2)
                legend(Theme.lavender, "System", hovered?.systemW ?? battery.systemLoadW)
                if history.contains(where: { $0.chargeW > 0.5 }) || battery.chargingWatts > 0.5 {
                    legend(charge, "Charge", hovered?.chargeW ?? battery.chargingWatts)
                }
                Spacer()
                if let hovered {
                    Text(ChartHover.timestamp(hovered.timestamp)).font(Theme.monoCaption).foregroundStyle(Theme.text2)
                }
            }
            Chart {
                ForEach(history) { sample in
                    AreaMark(x: .value("Time", sample.timestamp), y: .value("W", sample.systemW),
                             stacking: .standard)
                        .foregroundStyle(by: .value("Kind", "System"))
                        .interpolationMethod(.monotone)
                    AreaMark(x: .value("Time", sample.timestamp), y: .value("W", sample.chargeW),
                             stacking: .standard)
                        .foregroundStyle(by: .value("Kind", "Charge"))
                        .interpolationMethod(.monotone)
                }
                if let hovered {
                    RuleMark(x: .value("Time", hovered.timestamp))
                        .foregroundStyle(Theme.text1.opacity(0.25))
                }
            }
            .chartForegroundStyleScale(["System": Theme.lavender.opacity(0.7), "Charge": charge.opacity(0.32)])
            .chartLegend(.hidden)
            .chartYScale(domain: 0...top)
            .chartXAxis(.hidden)
            .chartYAxis {
                AxisMarks(position: .leading, values: [0, (top / 10).rounded(.down) * 10]) { value in
                    AxisValueLabel {
                        if let w = value.as(Double.self) {
                            Text(w == 0 ? "0" : "\(Int(w)) W").font(Theme.monoCaption).foregroundStyle(Theme.text3)
                        }
                    }
                }
            }
            .chartPlotStyle(content: ChartHover.plotStyle)
            .chartOverlay { proxy in ChartHover.overlay(proxy: proxy, hoverTime: $hoverTime) }
            .frame(height: ChartHover.height)
            .environment(\.layoutDirection, .leftToRight)
        }
    }

    private func legend(_ color: Color, _ label: String, _ watts: Double) -> some View {
        HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 1.5).fill(color).frame(width: 8, height: 8)
            Text(label).font(Theme.caption).foregroundStyle(Theme.text3)
            Text(Format.watts(watts)).font(Theme.monoCaption).foregroundStyle(Theme.text1)
                .contentTransition(.numericText())
        }
    }
}

private struct ChartTitle: View {
    let title: String
    let value: String
    let time: Date?
    let span: [ThermalSample]

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(Theme.body).foregroundStyle(Theme.text2)
            Text(value).font(Theme.monoMedium).foregroundStyle(Theme.text1).contentTransition(.numericText())
            Spacer()
            Text(time.map(ChartHover.timestamp) ?? spanText)
                .font(Theme.monoCaption)
                .foregroundStyle(time == nil ? Theme.text3 : Theme.text2)
        }
    }

    private var spanText: String {
        guard let first = span.first, let last = span.last else { return "collecting" }
        let minutes = max(1, Int(last.timestamp.timeIntervalSince(first.timestamp) / 60))
        return "\(minutes) min"
    }
}

enum ChartHover {
    static let height: CGFloat = 64

    static func sample(in history: [ThermalSample], near time: Date?) -> ThermalSample? {
        guard let time, !history.isEmpty else { return nil }
        return history.min { abs($0.timestamp.timeIntervalSince(time)) < abs($1.timestamp.timeIntervalSince(time)) }
    }

    static func timestamp(_ date: Date) -> String {
        date.formatted(date: .omitted, time: .standard)
    }

    static func plotStyle(_ plot: ChartPlotContent) -> some View {
        plot
            .overlay(alignment: .leading) { Rectangle().fill(Theme.text1.opacity(0.14)).frame(width: 1) }
            .overlay(alignment: .bottom) { Rectangle().fill(Theme.text1.opacity(0.14)).frame(height: 1) }
    }

    /// Transparent layer that turns pointer position into a time on the x axis.
    static func overlay(proxy: ChartProxy, hoverTime: Binding<Date?>) -> some View {
        GeometryReader { geometry in
            Rectangle()
                .fill(.clear)
                .contentShape(Rectangle())
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let location):
                        guard let plotFrame = proxy.plotFrame else { return }
                        let x = location.x - geometry[plotFrame].origin.x
                        hoverTime.wrappedValue = proxy.value(atX: x, as: Date.self)
                    case .ended:
                        hoverTime.wrappedValue = nil
                    }
                }
        }
    }
}
