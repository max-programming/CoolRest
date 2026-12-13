import SwiftUI

enum SettingsPane: String, CaseIterable, Identifiable {
    case general = "General"
    case menuBar = "Menu bar"
    case alerts = "Alerts"
    case about = "About"

    var id: String { rawValue }

    var glyph: DotGlyph {
        switch self {
        case .general: return .colon
        case .menuBar: return DotGlyph(rows: ["#####", ".....", "..#..", ".....", "..#.."])
        case .alerts: return .bell
        case .about: return .question
        }
    }
}

struct SettingsView: View {
    let monitor: ThermalMonitor
    @State private var pane: SettingsPane?

    init(monitor: ThermalMonitor, initialPane: SettingsPane = .general) {
        self.monitor = monitor
        _pane = State(initialValue: initialPane)
    }

    var body: some View {
        NavigationSplitView {
            List(SettingsPane.allCases, selection: $pane) { pane in
                HStack(spacing: 10) {
                    DotGridView(glyph: pane.glyph, size: 16, unlitOpacity: 0.14)
                    Text(pane.rawValue).font(Theme.body)
                }
                .tag(pane)
            }
            .navigationSplitViewColumnWidth(180)
        } detail: {
            Group {
                switch pane ?? .general {
                case .general: GeneralPane(monitor: monitor)
                case .menuBar: MenuBarPane(monitor: monitor)
                case .alerts: AlertsPane(monitor: monitor)
                case .about: AboutPane(monitor: monitor)
                }
            }
            .formStyle(.grouped)
            .font(Theme.body)
            .navigationTitle(pane?.rawValue ?? "Settings")
        }
        .frame(width: 680, height: 500)
    }
}

/// Title with a caption underneath, for form rows.
private struct SettingLabel: View {
    let title: String
    let caption: String

    init(_ title: String, caption: String) {
        self.title = title
        self.caption = caption
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
            Text(caption).font(Theme.caption).foregroundStyle(.secondary)
        }
    }
}

// MARK: - General

private struct GeneralPane: View {
    let monitor: ThermalMonitor
    @AppStorage(Preferences.useFahrenheit) private var useFahrenheit = false
    @AppStorage(Preferences.scanIntervalSeconds) private var scanIntervalSeconds = 4
    @AppStorage(Preferences.hotkey) private var hotkey = true
    @State private var launchAtLogin = Preferences.launchAtLogin

    var body: some View {
        Form {
            Section {
                Toggle("Launch at login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, enabled in
                        Preferences.launchAtLogin = enabled
                        launchAtLogin = Preferences.launchAtLogin
                    }
                Toggle(isOn: $hotkey) {
                    SettingLabel("Open CoolRest with \(HotKey.displayString)", caption: "Global shortcut, works from any app")
                }
                .onChange(of: hotkey) { _, enabled in HotKey.shared.setEnabled(enabled) }
            }
            Section("Units") {
                Picker("Temperature", selection: $useFahrenheit) {
                    Text("Celsius").tag(false)
                    Text("Fahrenheit").tag(true)
                }
                .pickerStyle(.segmented)
            }
            Section {
                Picker(selection: $scanIntervalSeconds) {
                    Text("2 seconds").tag(2)
                    Text("4 seconds").tag(4)
                    Text("10 seconds").tag(10)
                } label: {
                    SettingLabel("Read sensors every", caption: "IOKit reads only, no shell commands. Docker is checked less often.")
                }
            } header: {
                Text("Sampling")
            }
        }
    }
}

// MARK: - Menu bar

private struct MenuBarPane: View {
    let monitor: ThermalMonitor
    @AppStorage(Preferences.menuBarStyle) private var menuBarStyle = Preferences.MenuBarStyle.dotAndTemp.rawValue
    @AppStorage(Preferences.useFahrenheit) private var useFahrenheit = false

    private var style: Preferences.MenuBarStyle { .init(rawValue: menuBarStyle) ?? .dotAndTemp }

    var body: some View {
        Form {
            Section {
                Picker("Show", selection: $menuBarStyle) {
                    ForEach(Preferences.MenuBarStyle.allCases) { style in
                        Text(style.label).tag(style.rawValue)
                    }
                }
                .pickerStyle(.segmented)
            } footer: {
                Text("The grid rests as a colon, turns into a bolt while charging, and fills amber or red when the palm rest warms up.")
                    .font(Theme.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Section("Preview") {
                HStack(spacing: 0) {
                    preview("Cool", tempC: 31, watts: 9, charging: false, fast: false, level: .cool)
                    preview("Charging", tempC: 34, watts: 28, charging: true, fast: false, level: .cool)
                    preview("Fast charge", tempC: 36, watts: 72, charging: true, fast: true, level: .cool)
                    preview("Warm", tempC: 39, watts: 64, charging: true, fast: true, level: .warm)
                    preview("Hot", tempC: 43, watts: 91, charging: true, fast: true, level: .hot)
                }
                .padding(.vertical, 4)
            }
        }
    }

    private func preview(_ title: String, tempC: Int, watts: Int, charging: Bool, fast: Bool, level: ThermalLevel) -> some View {
        VStack(spacing: 8) {
            Image(nsImage: MenuBarIcon.image(tempC: tempC, watts: watts, isCharging: charging, isFastCharging: fast,
                                             level: level, style: style, useFahrenheit: useFahrenheit))
                // Template images take the foreground style; signal glyphs keep their colors.
                .foregroundStyle(Theme.text1)
                .frame(height: 22)
                .padding(.horizontal, 8)
                .background(Theme.fill, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            Text(title).font(Theme.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Alerts

private struct AlertsPane: View {
    let monitor: ThermalMonitor
    @AppStorage(Preferences.warmThresholdC) private var warmThresholdC = 38.0
    @AppStorage(Preferences.hotThresholdC) private var hotThresholdC = 41.0
    @AppStorage(Preferences.fastChargeAlertWatts) private var fastChargeWatts = 55.0
    @AppStorage(Preferences.alertsEnabled) private var alertsEnabled = true
    @AppStorage(Preferences.notifyCoolDown) private var notifyCoolDown = true
    @AppStorage(Preferences.cooldownMinutes) private var cooldownMinutes = 15
    @AppStorage(Preferences.useFahrenheit) private var useFahrenheit = false

    var body: some View {
        Form {
            Section {
                Toggle(isOn: $alertsEnabled) {
                    SettingLabel("Notify when the palm rest warms up", caption: "After three warm readings in a row, so brief spikes don't nag")
                }
                Toggle("Notify when it cools back down", isOn: $notifyCoolDown)
                Picker("Don't repeat for", selection: $cooldownMinutes) {
                    Text("5 minutes").tag(5)
                    Text("15 minutes").tag(15)
                    Text("30 minutes").tag(30)
                    Text("1 hour").tag(60)
                }
            }
            Section {
                ThermalScale(current: monitor.battery.temperatureC, warmC: warmThresholdC, hotC: hotThresholdC, fahrenheit: useFahrenheit)
                    .padding(.vertical, 6)
                threshold("Warm at", value: $warmThresholdC, range: 34...42, color: Theme.amber)
                threshold("Hot at", value: $hotThresholdC, range: 37...46, color: Theme.red)
            } header: {
                Text("Thresholds")
            }
            Section {
                LabeledContent {
                    HStack(spacing: 10) {
                        Slider(value: $fastChargeWatts, in: 35...95, step: 5).frame(width: 180)
                        Text("\(Int(fastChargeWatts)) W").font(Theme.mono).foregroundStyle(Theme.amber).frame(width: 46, alignment: .trailing)
                    }
                } label: {
                    SettingLabel("Fast charging from", caption: "Charge power above this shimmers amber")
                }
            }
            Section {
                HStack {
                    Spacer()
                    Button("Send Test Alert") { AlertCenter.shared.sendTestNotification(battery: monitor.battery) }
                }
            }
        }
        .onChange(of: warmThresholdC) { _, newWarm in
            if hotThresholdC <= newWarm + 1 { hotThresholdC = min(46, newWarm + 2) }
            monitor.refreshAllNow()
        }
        .onChange(of: hotThresholdC) { _, newHot in
            if warmThresholdC >= newHot - 1 { warmThresholdC = max(32, newHot - 2) }
            monitor.refreshAllNow()
        }
    }

    private func threshold(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, color: Color) -> some View {
        LabeledContent(title) {
            HStack(spacing: 10) {
                Slider(value: value, in: range, step: 0.5).frame(width: 180).tint(color)
                Text(Format.temperature(value.wrappedValue, fahrenheit: useFahrenheit))
                    .font(Theme.mono)
                    .foregroundStyle(color)
                    .frame(width: 64, alignment: .trailing)
                    .contentTransition(.numericText())
            }
        }
    }
}

/// A 30–48 °C strip: cool, warm and hot bands with a marker at the current reading.
private struct ThermalScale: View {
    let current: Double
    let warmC: Double
    let hotC: Double
    let fahrenheit: Bool

    private let low = 30.0
    private let high = 48.0

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            GeometryReader { geometry in
                let w = geometry.size.width
                let x = { (c: Double) in CGFloat((min(max(c, low), high) - low) / (high - low)) * w }
                ZStack(alignment: .leading) {
                    HStack(spacing: 2) {
                        Capsule().fill(Theme.cool.opacity(0.55)).frame(width: max(0, x(warmC) - 1))
                        Capsule().fill(Theme.amber.opacity(0.7)).frame(width: max(0, x(hotC) - x(warmC) - 2))
                        Capsule().fill(Theme.red.opacity(0.75))
                    }
                    .frame(height: 6)
                    if current > 0 {
                        Circle()
                            .fill(Theme.text1)
                            .overlay(Circle().strokeBorder(Theme.popoverBackground, lineWidth: 2))
                            .frame(width: 12, height: 12)
                            .offset(x: x(current) - 6)
                            .help("Now · \(Format.temperature(current, fahrenheit: fahrenheit))")
                    }
                }
                .frame(maxHeight: .infinity)
                .animation(Motion.reading, value: warmC)
                .animation(Motion.reading, value: hotC)
            }
            .frame(height: 14)
            HStack {
                Text(Format.temperatureRounded(low, fahrenheit: fahrenheit))
                Spacer()
                Text(current > 0 ? "Now \(Format.temperature(current, fahrenheit: fahrenheit))" : "")
                    .foregroundStyle(Theme.text2)
                Spacer()
                Text(Format.temperatureRounded(high, fahrenheit: fahrenheit))
            }
            .font(Theme.monoCaption)
            .foregroundStyle(Theme.text3)
        }
    }
}

// MARK: - About

private struct AboutPane: View {
    let monitor: ThermalMonitor

    private var version: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "dev"
    }

    var body: some View {
        VStack(spacing: 14) {
            Spacer()
            DotGridView(glyph: DotGlyph.status(level: monitor.level, isCharging: monitor.battery.isCharging,
                                               isFastCharging: monitor.battery.isFastCharging),
                        size: 72, unlitOpacity: 0.1)
            Text("CoolRest").font(Theme.displaySans).foregroundStyle(Theme.text1)
            Text("Palm-rest temperature and power, in the menu bar.")
                .font(Theme.body)
                .foregroundStyle(Theme.text2)
            Text("Version \(version) · IOKit only · no helpers, no shell polling")
                .font(Theme.monoCaption)
                .foregroundStyle(Theme.text3)
            HStack(spacing: 14) {
                Link("GitHub", destination: URL(string: "https://github.com/max-programming/CoolRest")!)
                Text("·").foregroundStyle(Theme.text3)
                Link("Report an issue", destination: URL(string: "https://github.com/max-programming/CoolRest/issues/new/choose")!)
                Text("·").foregroundStyle(Theme.text3)
                Link("usmans.me", destination: URL(string: "https://usmans.me")!)
            }
            .font(Theme.caption)
            .padding(.top, 4)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
