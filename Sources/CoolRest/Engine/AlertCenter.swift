import Foundation
import UserNotifications

@MainActor
final class AlertCenter: NSObject, UNUserNotificationCenterDelegate {
    static let shared = AlertCenter()

    static let categoryThermal = "COOLREST_THERMAL"
    static let actionSnooze = "COOLREST_SNOOZE_30M"
    static let actionOpen = "COOLREST_OPEN"

    var onSnoozeRequested: (() -> Void)?
    var onOpenRequested: (() -> Void)?

    private var lastAlertDate: Date?
    private var lastAlertLevel: ThermalLevel = .cool
    private var elevatedStreak: Int = 0
    private var wasHotOrWarm = false
    private(set) var snoozedUntil: Date?

    private var isBundledApp: Bool {
        Bundle.main.bundleURL.pathExtension == "app" && Bundle.main.bundleIdentifier != nil
    }

    func setup() {
        guard isBundledApp else { return }
        let center = UNUserNotificationCenter.current()
        center.delegate = self

        let snooze = UNNotificationAction(identifier: Self.actionSnooze, title: "Snooze 30m", options: [])
        let open = UNNotificationAction(identifier: Self.actionOpen, title: "Inspect", options: [.foreground])
        let category = UNNotificationCategory(
            identifier: Self.categoryThermal,
            actions: [open, snooze],
            intentIdentifiers: [],
            options: []
        )
        center.setNotificationCategories([category])

        Task {
            _ = try? await center.requestAuthorization(options: [.alert, .sound])
        }
    }

    var isSnoozed: Bool {
        guard let until = snoozedUntil else { return false }
        return until > Date()
    }

    func snooze(minutes: Int = 30) {
        snoozedUntil = Date().addingTimeInterval(TimeInterval(minutes * 60))
    }

    func clearSnooze() {
        snoozedUntil = nil
    }

    func evaluate(battery: BatteryTelemetry, diagnosis: HeatDiagnosis, level: ThermalLevel) {
        guard isBundledApp, Preferences.isAlertsEnabled else { return }
        guard battery.temperatureC > 5 else { return }

        if let until = snoozedUntil, until > Date() {
            return
        } else if snoozedUntil != nil {
            snoozedUntil = nil
        }

        if level >= .warm {
            elevatedStreak += 1
            // Require 3 consecutive elevated readings (~12s) so brief spikes don't nag
            guard elevatedStreak >= 3 else { return }

            let cooldown = TimeInterval(Preferences.currentCooldownMinutes * 60)
            let escalated = level > lastAlertLevel
            let cooldownElapsed = lastAlertDate.map { Date().timeIntervalSince($0) >= cooldown } ?? true

            if escalated || cooldownElapsed {
                let tempText = Format.temperature(battery.temperatureC)
                let title = level == .hot
                    ? "Palm rest hot (\(tempText))"
                    : "Palm rest warming up (\(tempText))"
                postNotification(
                    id: "coolrest-thermal-\(Int(Date().timeIntervalSince1970))",
                    title: title,
                    body: diagnosis.detail,
                    sound: level == .hot
                )
                lastAlertDate = Date()
                lastAlertLevel = level
                wasHotOrWarm = true
            }
        } else {
            elevatedStreak = 0
            // Optional cool-down notification once temp settles well below warm threshold
            let coolThreshold = Preferences.currentWarmC - 3.5
            if wasHotOrWarm && Preferences.isNotifyCoolDown && battery.temperatureC <= coolThreshold {
                let tempText = Format.temperature(battery.temperatureC)
                postNotification(
                    id: "coolrest-cooldown",
                    title: "Palm rest cooled down (\(tempText))",
                    body: "Battery temperature is back in the comfortable range.",
                    sound: false
                )
                wasHotOrWarm = false
                lastAlertLevel = .cool
            }
        }
    }

    func sendTestNotification(battery: BatteryTelemetry) {
        guard isBundledApp else { return }
        let tempText = Format.temperature(battery.temperatureC)
        postNotification(
            id: "coolrest-test-\(Int(Date().timeIntervalSince1970))",
            title: "CoolRest alerts are working",
            body: "Current palm-rest battery temperature is \(tempText). You'll be notified at \(Format.temperature(Preferences.currentWarmC)) and \(Format.temperature(Preferences.currentHotC)).",
            sound: true
        )
    }

    private func postNotification(id: String, title: String, body: String, sound: Bool) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.categoryIdentifier = Self.categoryThermal
        if sound {
            content.sound = .default
        }
        let request = UNNotificationRequest(identifier: id, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let actionID = response.actionIdentifier
        Task { @MainActor in
            if actionID == Self.actionSnooze {
                self.snooze(minutes: 30)
                self.onSnoozeRequested?()
            } else {
                self.onOpenRequested?()
            }
        }
        completionHandler()
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound])
    }
}
