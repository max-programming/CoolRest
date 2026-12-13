import Foundation
import ServiceManagement

enum Preferences {
    static let warmThresholdC = "warmThresholdC"
    static let hotThresholdC = "hotThresholdC"
    static let fastChargeAlertWatts = "fastChargeAlertWatts"
    static let alertsEnabled = "alertsEnabled"
    static let notifyCoolDown = "notifyCoolDown"
    static let cooldownMinutes = "cooldownMinutes"
    static let scanIntervalSeconds = "scanIntervalSeconds"
    static let menuBarStyle = "menuBarStyle"
    static let useFahrenheit = "useFahrenheit"
    static let hotkey = "globalHotkey"

    enum MenuBarStyle: String, CaseIterable, Identifiable, Sendable {
        case dotAndTemp = "dotAndTemp"
        case dotAndTempWatts = "dotAndTempWatts"
        case dotOnly = "dotOnly"

        var id: String { rawValue }

        var label: String {
            switch self {
            case .dotAndTemp: return "Grid + temp"
            case .dotAndTempWatts: return "Grid + temp + watts"
            case .dotOnly: return "Grid only"
            }
        }
    }

    static func register() {
        UserDefaults.standard.register(defaults: [
            warmThresholdC: 38.0,
            hotThresholdC: 41.0,
            fastChargeAlertWatts: 55.0,
            alertsEnabled: true,
            notifyCoolDown: true,
            cooldownMinutes: 15,
            scanIntervalSeconds: 4,
            menuBarStyle: MenuBarStyle.dotAndTemp.rawValue,
            useFahrenheit: false,
            hotkey: true
        ])
    }

    static var currentWarmC: Double {
        UserDefaults.standard.double(forKey: warmThresholdC)
    }

    static var currentHotC: Double {
        UserDefaults.standard.double(forKey: hotThresholdC)
    }

    static var currentFastChargeW: Double {
        UserDefaults.standard.double(forKey: fastChargeAlertWatts)
    }

    static var isAlertsEnabled: Bool {
        UserDefaults.standard.bool(forKey: alertsEnabled)
    }

    static var isNotifyCoolDown: Bool {
        UserDefaults.standard.bool(forKey: notifyCoolDown)
    }

    static var currentCooldownMinutes: Int {
        max(1, UserDefaults.standard.integer(forKey: cooldownMinutes))
    }

    static var currentScanInterval: TimeInterval {
        let s = UserDefaults.standard.integer(forKey: scanIntervalSeconds)
        return TimeInterval(max(2, s))
    }

    static var currentUseFahrenheit: Bool {
        UserDefaults.standard.bool(forKey: useFahrenheit)
    }

    static var launchAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            do {
                if newValue {
                    try SMAppService.mainApp.register()
                } else {
                    try SMAppService.mainApp.unregister()
                }
            } catch {
                // Ignore if running outside an .app bundle during `swift run`
            }
        }
    }
}
