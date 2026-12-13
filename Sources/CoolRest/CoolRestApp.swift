import AppKit
import SwiftUI

@main
struct CoolRestApp: App {
    @NSApplicationDelegateAdaptor private var appDelegate: AppDelegate
    /// Held as a plain reference: each view observes only what it reads, so sensor
    /// ticks never rebuild the App's scenes or the menu bar label.
    private let monitor: ThermalMonitor

    init() {
        FontLoader.registerBundledFonts()
        Preferences.register()
        _ = NSApplication.shared
        let monitor = ThermalMonitor()
        self.monitor = monitor
        SnapshotRenderer.runIfRequested(monitor: monitor)
        AlertCenter.shared.setup()
        HotKey.shared.setEnabled(UserDefaults.standard.bool(forKey: Preferences.hotkey))
        monitor.start()
    }

    var body: some Scene {
        MenuBarExtra {
            PopoverRoot(monitor: monitor)
        } label: {
            MenuBarLabel(monitor: monitor, menuBar: monitor.menuBar)
        }
        .menuBarExtraStyle(.window)

        Window("CoolRest Settings", id: "settings") {
            SettingsView(monitor: monitor)
        }
        .windowResizability(.contentSize)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    static var openSettings: (@MainActor () -> Void)?

    func applicationDidFinishLaunching(_ notification: Notification) {
        AlertCenter.shared.onOpenRequested = {
            if !StatusItemOpener.open() { Self.openSettings?() }
        }
    }

    /// Opening CoolRest again (Finder, Spotlight) opens the popover, or Settings when
    /// the menu bar is hiding the icon, so the app is always reachable.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if StatusItemOpener.isShowing {
            StatusItemOpener.open()
        } else {
            Self.openSettings?()
        }
        return false
    }
}

/// Reads only `MenuBarState`, so the status item redraws only when the rounded
/// temperature, watt readout, or alert state changes (each redraw costs WindowServer work).
struct MenuBarLabel: View {
    let monitor: ThermalMonitor
    let menuBar: MenuBarState
    @AppStorage(Preferences.menuBarStyle) private var styleRaw = Preferences.MenuBarStyle.dotAndTemp.rawValue
    @AppStorage(Preferences.useFahrenheit) private var useFahrenheit = false
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        let style = Preferences.MenuBarStyle(rawValue: styleRaw) ?? .dotAndTemp
        Image(nsImage: MenuBarIcon.image(
            tempC: menuBar.roundedTempC,
            watts: menuBar.roundedWatts,
            isCharging: menuBar.isCharging,
            isFastCharging: menuBar.isFastCharging,
            level: menuBar.level,
            style: style,
            useFahrenheit: useFahrenheit
        ))
        .accessibilityLabel("CoolRest, \(Format.temperatureRounded(Double(menuBar.roundedTempC), fahrenheit: useFahrenheit)), \(menuBar.level.label)")
        .task {
            let openSettings: @MainActor () -> Void = {
                NSApp.activate(ignoringOtherApps: true)
                openWindow(id: "settings")
            }
            AppDelegate.openSettings = openSettings
            StatusItemMenu.install(monitor: monitor, openSettings: openSettings)
        }
    }
}
