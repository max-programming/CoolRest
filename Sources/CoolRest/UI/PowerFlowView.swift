import SwiftUI

/// Live power bus: Wall → Mac ↔ Battery. Dots travel along each active link at a
/// speed that follows its wattage. Animates only while visible (the popover), capped
/// at 20 fps; under Reduce Motion the dots hold still and a chevron shows direction.
struct PowerFlowView: View {
    let battery: BatteryTelemetry
    var focus: PowerBarFocus? = nil

    private var flow: PowerFlow { battery.flow }
    private var chargeColor: Color { Theme.chargeColor(fast: battery.isFastCharging) }

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            FlowNode(
                symbol: battery.isExternalConnected ? "powerplug.portrait.fill" : "powerplug.portrait",
                tint: Theme.text1,
                title: "Wall",
                value: battery.isExternalConnected ? Format.watts(battery.systemPowerInW) : "—",
                caption: wallCaption,
                isActive: battery.isExternalConnected,
                isDimmed: focus == .system || focus == .charging
            )
            FlowLink(
                watts: battery.isExternalConnected ? battery.systemPowerInW : 0,
                direction: battery.isExternalConnected ? .forward : .idle,
                color: Theme.text1.opacity(0.75)
            )
            FlowNode(
                symbol: "laptopcomputer",
                tint: Theme.lavender,
                title: "Mac",
                value: Format.watts(battery.systemLoadW),
                caption: "System load",
                isActive: true,
                isDimmed: focus == .charging || focus == .headroom
            )
            FlowLink(
                watts: abs(battery.batteryPowerW),
                direction: batteryDirection,
                color: flow == .charging ? chargeColor : Theme.lavender
            )
            FlowNode(
                symbol: batterySymbol,
                tint: flow == .charging ? chargeColor : (flow == .bypass ? Theme.text2 : Theme.lavender),
                title: "Battery",
                value: batteryValue,
                caption: batteryCaption,
                isActive: flow != .bypass,
                isDimmed: focus == .system || focus == .headroom
            )
        }
        .animation(Motion.hover, value: focus)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilitySummary)
    }

    private var batteryDirection: FlowLink.Direction {
        switch flow {
        case .charging: return .forward
        case .assisting, .battery: return .backward
        case .bypass: return .idle
        }
    }

    private var wallCaption: String {
        guard battery.isExternalConnected else { return "Unplugged" }
        if let watts = battery.adapterWatts { return "\(watts) W adapter" }
        return "Adapter"
    }

    private var batterySymbol: String {
        if flow == .charging { return "battery.100percent.bolt" }
        switch battery.chargePercent {
        case ..<13: return "battery.0percent"
        case ..<38: return "battery.25percent"
        case ..<63: return "battery.50percent"
        case ..<88: return "battery.75percent"
        default: return "battery.100percent"
        }
    }

    private var batteryValue: String {
        switch flow {
        case .charging: return "+" + Format.watts(battery.chargingWatts)
        case .assisting, .battery: return "−" + Format.watts(battery.dischargingWatts)
        case .bypass: return "Idle"
        }
    }

    private var batteryCaption: String {
        let percent = "\(battery.chargePercent)%"
        if flow == .bypass {
            if battery.isChargeHeld { return "\(percent) · held" }
            return battery.fullyCharged ? "\(percent) · full" : percent
        }
        if let minutes = battery.timeRemainingMinutes { return "\(percent) · \(Format.minutes(minutes))" }
        return percent
    }

    private var accessibilitySummary: String {
        switch flow {
        case .charging:
            return "Wall \(Format.watts(battery.systemPowerInW)), Mac using \(Format.watts(battery.systemLoadW)), battery charging at \(Format.watts(battery.chargingWatts))"
        case .bypass:
            return "Wall \(Format.watts(battery.systemPowerInW)) powering the Mac directly, battery idle at \(battery.chargePercent)%"
        case .assisting:
            return "Charger and battery together powering \(Format.watts(battery.systemLoadW))"
        case .battery:
            return "On battery, Mac drawing \(Format.watts(battery.systemLoadW)), \(battery.chargePercent)% left"
        }
    }
}

private struct FlowNode: View {
    let symbol: String
    let tint: Color
    let title: String
    let value: String
    let caption: String
    let isActive: Bool
    var isDimmed = false

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(isActive ? tint : Theme.text3)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 34, height: 28)
                .background(Theme.chip, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Theme.chipStroke, lineWidth: 0.5))
            VStack(spacing: 1) {
                Text(value)
                    .font(Theme.monoMedium)
                    .foregroundStyle(isActive ? Theme.text1 : Theme.text3)
                    .contentTransition(.numericText())
                    .animation(Motion.reading, value: value)
                Text(caption)
                    .font(Theme.caption)
                    .foregroundStyle(Theme.text3)
            }
            .lineLimit(1)
            .fixedSize()
        }
        .frame(width: 84)
        .opacity(isDimmed ? 0.4 : 1)
    }
}

struct FlowLink: View {
    enum Direction { case forward, backward, idle }

    let watts: Double
    let direction: Direction
    let color: Color
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let spacing: CGFloat = 12
    private let dot: CGFloat = 3.5

    /// Points per second: brisk enough to read as "more", never frantic.
    private var speed: Double { min(48, 10 + watts * 0.45) }

    var body: some View {
        Group {
            if direction == .idle || reduceMotion {
                canvas(phase: 0)
            } else {
                TimelineView(.animation(minimumInterval: 1 / 20)) { timeline in
                    let t = timeline.date.timeIntervalSinceReferenceDate
                    canvas(phase: CGFloat((t * speed).truncatingRemainder(dividingBy: Double(spacing))))
                }
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 28)
        .accessibilityHidden(true)
    }

    private func canvas(phase: CGFloat) -> some View {
        Canvas { context, size in
            let y = size.height / 2
            let inset: CGFloat = 4
            var track = Path()
            track.move(to: CGPoint(x: inset, y: y))
            track.addLine(to: CGPoint(x: size.width - inset, y: y))
            context.stroke(track, with: .color(Theme.barTrack), style: StrokeStyle(lineWidth: 2, lineCap: .round))
            guard direction != .idle else { return }

            let length = size.width - inset * 2
            if reduceMotion {
                // Static dots plus a chevron for direction.
                var x: CGFloat = inset + spacing / 2
                while x < size.width - inset {
                    context.fill(Path(ellipseIn: CGRect(x: x - dot / 2, y: y - dot / 2, width: dot, height: dot)),
                                 with: .color(color.opacity(0.45)))
                    x += spacing
                }
                var chevron = Path()
                let cx = size.width / 2, s: CGFloat = 3.5
                let d: CGFloat = direction == .forward ? 1 : -1
                chevron.move(to: CGPoint(x: cx - s * d, y: y - s))
                chevron.addLine(to: CGPoint(x: cx + s * d, y: y))
                chevron.addLine(to: CGPoint(x: cx - s * d, y: y + s))
                context.stroke(chevron, with: .color(color), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                return
            }

            var offset = phase
            while offset < length + spacing {
                let travelled = direction == .forward ? offset : length - offset
                let x = inset + travelled
                if x >= inset, x <= size.width - inset {
                    // Fade in and out at the ends so dots emerge from and sink into the nodes.
                    let edge = min(x - inset, size.width - inset - x)
                    let alpha = min(1, edge / 10)
                    context.fill(Path(ellipseIn: CGRect(x: x - dot / 2, y: y - dot / 2, width: dot, height: dot)),
                                 with: .color(color.opacity(Double(alpha))))
                }
                offset += spacing
            }
        }
    }
}
