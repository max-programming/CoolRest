import AppKit
import Carbon.HIToolbox

/// Finds and clicks the MenuBarExtra's status bar button (SwiftUI exposes no handle to it).
@MainActor
enum StatusItemOpener {
    /// Returns false when there's no icon to click.
    @discardableResult
    static func open() -> Bool {
        NSApp.activate(ignoringOtherApps: true)
        guard let button else { return false }
        button.performClick(nil)
        return true
    }

    /// Whether the icon is on screen. On macOS 27 the menu bar can tuck it into the
    /// overflow, behind the notch, or hide it in System Settings → Menu Bar.
    static var isShowing: Bool {
        guard let window = button?.window else { return false }
        return window.isVisible && window.occlusionState.contains(.visible)
    }

    static var button: NSStatusBarButton? {
        NSApp.windows.lazy.compactMap { findButton(in: $0.contentView) }.first
    }

    static func findButton(in view: NSView?) -> NSStatusBarButton? {
        guard let view else { return nil }
        if let button = view as? NSStatusBarButton { return button }
        for subview in view.subviews {
            if let button = findButton(in: subview) { return button }
        }
        return nil
    }
}

/// Right-click (or Control-click) menu for the menu bar icon. MenuBarExtra has no
/// API for one, so watch for secondary clicks on its status bar button.
@MainActor
enum StatusItemMenu {
    private static var eventMonitor: Any?

    static func install(monitor: ThermalMonitor, openSettings: @escaping @MainActor () -> Void) {
        guard eventMonitor == nil else { return }
        eventMonitor = NSEvent.addLocalMonitorForEvents(matching: [.rightMouseDown, .leftMouseDown]) { event in
            let secondary = event.type == .rightMouseDown || event.modifierFlags.contains(.control)
            guard secondary else { return event }
            let contentView = event.window?.contentView
            let handled = MainActor.assumeIsolated { () -> Bool in
                guard let button = StatusItemOpener.findButton(in: contentView) else { return false }
                show(from: button, monitor: monitor, openSettings: openSettings)
                return true
            }
            return handled ? nil : event
        }
    }

    private static func show(from button: NSStatusBarButton, monitor: ThermalMonitor, openSettings: @escaping @MainActor () -> Void) {
        let menu = NSMenu()
        menu.autoenablesItems = false

        let battery = monitor.battery
        let status = NSMenuItem(
            title: "\(Format.temperature(battery.temperatureC)) · \(monitor.level.label) · \(battery.flow.label)",
            action: nil, keyEquivalent: ""
        )
        status.isEnabled = false
        menu.addItem(status)
        menu.addItem(.separator())

        menu.addItem(ActionItem("Open CoolRest") { StatusItemOpener.open() })

        if let until = monitor.snoozedUntil, until > Date() {
            menu.addItem(ActionItem("Resume Alerts (snoozed until \(until.formatted(date: .omitted, time: .shortened)))") {
                monitor.clearSnooze()
            })
        } else {
            let snooze = NSMenuItem(title: "Snooze Alerts", action: nil, keyEquivalent: "")
            let sub = NSMenu()
            for (title, minutes) in [("30 Minutes", 30), ("1 Hour", 60), ("3 Hours", 180)] {
                sub.addItem(ActionItem(title) { monitor.snoozeAlerts(minutes: minutes) })
            }
            snooze.submenu = sub
            menu.addItem(snooze)
        }

        let count = monitor.dockerContainers.count
        let docker = ActionItem(count > 0 ? "Stop All Docker Containers (\(count))" : "Stop All Docker Containers") {
            monitor.stopAllDocker()
        }
        docker.isEnabled = count > 0 && !monitor.isStoppingDocker
        menu.addItem(docker)

        menu.addItem(.separator())
        menu.addItem(ActionItem("Battery Settings…") { monitor.openBatterySettings() })
        menu.addItem(ActionItem("Activity Monitor") { monitor.openActivityMonitor() })

        menu.addItem(.separator())
        let settings = ActionItem("Settings…", action: openSettings)
        settings.keyEquivalent = ","
        menu.addItem(settings)
        let quit = ActionItem("Quit CoolRest") { NSApp.terminate(nil) }
        quit.keyEquivalent = "q"
        menu.addItem(quit)

        button.highlight(true)
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.maxY + 5), in: button)
        button.highlight(false)
    }
}

/// A menu item that runs a closure.
@MainActor
private final class ActionItem: NSMenuItem {
    private let handler: @MainActor () -> Void

    init(_ title: String, action handler: @escaping @MainActor () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(run), keyEquivalent: "")
        target = self
    }

    required init(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    @objc private func run() {
        handler()
    }
}

/// Global ⌃⌥C ("Cool") shortcut that opens the popover, via Carbon's hot key API —
/// the only public way to register a system-wide shortcut without Accessibility access.
@MainActor
final class HotKey {
    static let shared = HotKey()
    static let displayString = "⌃⌥C"

    private var hotKeyRef: EventHotKeyRef?
    private var handlerRef: EventHandlerRef?

    func setEnabled(_ enabled: Bool) {
        enabled ? register() : unregister()
    }

    private func register() {
        guard hotKeyRef == nil else { return }
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            Task { @MainActor in
                if !StatusItemOpener.open() { AppDelegate.openSettings?() }
            }
            return noErr
        }, 1, &eventType, nil, &handlerRef)
        let id = EventHotKeyID(signature: OSType(0x434F_4F4C), id: 1) // "COOL"
        RegisterEventHotKey(UInt32(kVK_ANSI_C), UInt32(controlKey | optionKey), id, GetApplicationEventTarget(), 0, &hotKeyRef)
    }

    private func unregister() {
        if let hotKeyRef { UnregisterEventHotKey(hotKeyRef) }
        if let handlerRef { RemoveEventHandler(handlerRef) }
        hotKeyRef = nil
        handlerRef = nil
    }
}
