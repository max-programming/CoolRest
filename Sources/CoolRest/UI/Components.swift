import AppKit
import SwiftUI

// MARK: - Status dots

/// Vertical two-dot thermal colon, CoolRest's signature mark. Glows when warm or
/// fast-charging; breathes gently when hot (static under Reduce Motion).
struct ThermalColonDots: View {
    let level: ThermalLevel
    var isFastCharging: Bool = false
    var dot: CGFloat = 4
    var gap: CGFloat = 3

    private var color: Color {
        if level == .hot { return Theme.red }
        if level == .warm || isFastCharging { return Theme.amber }
        return Theme.cool
    }

    private var glows: Bool { level >= .warm || isFastCharging }

    var body: some View {
        VStack(spacing: gap) {
            dotView(opacity: 1)
            dotView(opacity: glows ? 1 : 0.6)
        }
        .pulse(level == .hot)
        .animation(Motion.hover, value: level)
        .accessibilityHidden(true)
    }

    private func dotView(opacity: Double) -> some View {
        Circle()
            .fill(color.opacity(opacity))
            .frame(width: dot, height: dot)
            .shadow(color: glows ? color.opacity(0.7) : .clear, radius: 2.5)
    }
}

// MARK: - Ambient motion

/// Dims the content and sweeps a band of full brightness across it, left to right.
/// Marks live energy (fast charging). Off under Reduce Motion.
struct Shimmer: ViewModifier {
    let isActive: Bool
    var period: TimeInterval = 1.8
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        if isActive && !reduceMotion {
            content.mask {
                TimelineView(.animation(minimumInterval: 1 / 30)) { timeline in
                    GeometryReader { geometry in
                        let width = geometry.size.width
                        let band = max(width * 0.6, 24)
                        let progress = timeline.date.timeIntervalSinceReferenceDate
                            .truncatingRemainder(dividingBy: period) / period
                        ZStack(alignment: .leading) {
                            Rectangle().fill(.black.opacity(0.55))
                            LinearGradient(colors: [.clear, .black, .clear], startPoint: .leading, endPoint: .trailing)
                                .frame(width: band)
                                .offset(x: -band + (width + band) * progress)
                        }
                    }
                }
            }
        } else {
            content
        }
    }
}

/// Slow opacity breathing for a hot signal. ~0.6 Hz, well away from the 0.2 Hz
/// vestibular trouble zone. Static under Reduce Motion.
struct Pulse: ViewModifier {
    let isActive: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        if isActive && !reduceMotion {
            TimelineView(.animation(minimumInterval: 1 / 20)) { timeline in
                let t = timeline.date.timeIntervalSinceReferenceDate
                let phase = (sin(t * 2 * .pi / 1.6) + 1) / 2
                content.opacity(0.55 + 0.45 * phase)
            }
        } else {
            content
        }
    }
}

extension View {
    func shimmer(_ isActive: Bool) -> some View { modifier(Shimmer(isActive: isActive)) }
    func pulse(_ isActive: Bool) -> some View { modifier(Pulse(isActive: isActive)) }

    /// Row hover highlight used across lists.
    func hoverHighlight(_ isHovered: Bool, radius: CGFloat = 9) -> some View {
        background(isHovered ? Theme.hover : .clear, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

// MARK: - Readings

/// A number + unit pair that rolls between values (numeric content transition).
struct Reading: View {
    let number: String
    let unit: String
    var numberFont: Font = Theme.display
    var unitFont: Font = Theme.mono
    var color: Color = Theme.text1
    var spacing: CGFloat = 3
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(alignment: .lastTextBaseline, spacing: spacing) {
            Text(number)
                .font(numberFont)
                .foregroundStyle(color)
                .contentTransition(reduceMotion ? .opacity : .numericText())
                .monospacedDigit()
            Text(unit)
                .font(unitFont)
                .foregroundStyle(Theme.text3)
        }
        .animation(reduceMotion ? nil : Motion.reading, value: number)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Sparkline

struct Sparkline: View {
    let values: [Double]
    var color: Color = Theme.text1.opacity(0.75)
    var lineWidth: CGFloat = 1.4
    var threshold: Double? = nil
    var minSpan: Double = 3.0

    var body: some View {
        GeometryReader { geometry in
            if values.count > 1, let rawLow = values.min(), let rawHigh = values.max() {
                let lowCandidate = threshold.map { min(rawLow, $0 - 1) } ?? rawLow
                let highCandidate = threshold.map { max(rawHigh, $0 + 1) } ?? rawHigh
                let center = (lowCandidate + highCandidate) / 2
                let span = max(highCandidate - lowCandidate, minSpan)
                let low = center - span / 2

                ZStack {
                    if let threshold {
                        let y = yPos(threshold, low: low, span: span, height: geometry.size.height)
                        Path { p in
                            p.move(to: CGPoint(x: 0, y: y))
                            p.addLine(to: CGPoint(x: geometry.size.width, y: y))
                        }
                        .stroke(Theme.amber.opacity(0.45), style: StrokeStyle(lineWidth: 0.75, dash: [3, 3]))
                    }
                    Path { path in
                        for (index, value) in values.enumerated() {
                            let x = geometry.size.width * CGFloat(index) / CGFloat(values.count - 1)
                            let y = yPos(value, low: low, span: span, height: geometry.size.height)
                            index == 0 ? path.move(to: CGPoint(x: x, y: y)) : path.addLine(to: CGPoint(x: x, y: y))
                        }
                    }
                    .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
                }
            } else {
                Path { path in
                    path.move(to: CGPoint(x: 0, y: geometry.size.height * 0.6))
                    path.addLine(to: CGPoint(x: geometry.size.width, y: geometry.size.height * 0.6))
                }
                .stroke(Theme.text3, style: StrokeStyle(lineWidth: 1.2, lineCap: .round, dash: [2, 3]))
            }
        }
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityHidden(true)
    }

    private func yPos(_ value: Double, low: Double, span: Double, height: CGFloat) -> CGFloat {
        let norm = min(1, max(0, (value - low) / span))
        return height * (1 - CGFloat(norm)) * 0.82 + height * 0.09
    }
}

// MARK: - Chrome

/// Header row shared by every popover page: optional back button, centred title.
struct PageHeader: View {
    let title: String
    var back: (() -> Void)? = nil

    var body: some View {
        ZStack {
            Text(title)
                .font(Theme.bodyMedium)
                .foregroundStyle(Theme.text1)
                .lineLimit(1)
                .padding(.horizontal, 28)
                .contentTransition(.opacity)
                .id(title)
                .transition(.opacity)
            if let back {
                HStack {
                    Button(action: back) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Theme.text2)
                            .frame(width: 22, height: 22)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(PressableStyle())
                    .keyboardShortcut(.cancelAction)
                    .help("Back")
                    .accessibilityLabel("Back")
                    Spacer()
                }
                .padding(.leading, -4)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 20)
        .animation(Motion.hover, value: title)
    }
}

struct SectionDivider: View {
    var body: some View {
        Rectangle().fill(Theme.separator).frame(height: 0.5)
    }
}

/// Small section label with optional trailing caption, used above lists.
struct SectionLabel: View {
    let title: String
    var trailing: String? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(Theme.captionMedium).foregroundStyle(Theme.text2)
            Spacer(minLength: 8)
            if let trailing {
                Text(trailing).font(Theme.monoCaption).foregroundStyle(Theme.text3)
            }
        }
    }
}

/// Scales slightly on press. Press feedback is the one motion that always earns its place.
struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }
}

struct IconButton: View {
    let systemName: String
    var tint: Color = Theme.text2
    var background: Color = .clear
    var size: CGFloat = 26
    var help: String = ""
    let action: () -> Void

    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(hovered ? Theme.text1 : tint)
                .frame(width: size, height: size)
                .background(hovered ? Theme.fill : background, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .onHover { hovered = $0 }
        .animation(Motion.hover, value: hovered)
        .help(help)
        .accessibilityLabel(help)
    }
}

struct PillButtonStyle: ButtonStyle {
    enum Kind { case primary, secondary, destructive, amber }
    var kind: Kind = .secondary
    var compact = false

    func makeBody(configuration: Configuration) -> some View {
        PillBody(configuration: configuration, kind: kind, compact: compact)
    }

    private struct PillBody: View {
        let configuration: ButtonStyleConfiguration
        let kind: Kind
        let compact: Bool
        @State private var hovered = false
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            configuration.label
                .font(compact ? Theme.captionMedium : (kind == .secondary ? Theme.body : Theme.bodyMedium))
                .foregroundStyle(foreground)
                .padding(.horizontal, compact ? 9 : 12)
                .frame(height: compact ? 24 : 30)
                .background(background.opacity(configuration.isPressed ? 0.75 : (hovered ? 0.88 : 1)),
                            in: RoundedRectangle(cornerRadius: compact ? 7 : 8, style: .continuous))
                .contentShape(Rectangle())
                .scaleEffect(configuration.isPressed ? 0.97 : 1)
                .opacity(isEnabled ? 1 : 0.5)
                .onHover { hovered = $0 }
                .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
                .animation(Motion.hover, value: hovered)
        }

        private var foreground: Color {
            switch kind {
            case .primary: return Theme.onPrimary
            case .secondary: return Theme.text1
            case .destructive: return compact ? Theme.softRed : .white
            case .amber: return Theme.amber
            }
        }

        private var background: Color {
            switch kind {
            case .primary: return Theme.text1
            case .secondary: return hovered ? Theme.fill.opacity(1.6) : Theme.fill
            case .destructive: return compact ? Theme.red.opacity(0.14) : Theme.red
            case .amber: return Theme.amber.opacity(0.14)
            }
        }
    }
}

/// Label column + value, for spec lists (WhatThePort-style info rows).
struct InfoRow<Value: View>: View {
    let label: String
    @ViewBuilder var value: Value

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(label)
                .font(Theme.caption)
                .foregroundStyle(Theme.text3)
                .frame(width: 84, alignment: .leading)
            value
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 0)
        }
        .frame(minHeight: 26)
    }
}

struct Disclosure: View {
    let title: String
    let expanded: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Text(title).font(Theme.caption).foregroundStyle(Theme.text3)
                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(Theme.text3)
                    .rotationEffect(.degrees(expanded ? 180 : 0))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Power share bar

enum PowerBarFocus: Equatable {
    case charging
    case system
    case headroom
}

/// Adapter (or thermal-comfort) capacity as a thin track, with charging and
/// system draw as raised segments. Hovering a segment lifts it and refocuses the
/// header, like WhatThePort's memory bar.
struct PowerShareBar: View {
    let battery: BatteryTelemetry
    @Binding var focus: PowerBarFocus?

    private let spacing: CGFloat = 2

    private var ceilingWatts: Double {
        if battery.isExternalConnected {
            return max(Double(battery.adapterWatts ?? 96), battery.chargingWatts + battery.systemLoadW, 30)
        }
        // On battery, draw against a 45 W comfort envelope.
        return max(45, battery.systemLoadW * 1.2)
    }

    private var chargingWatts: Double { battery.isExternalConnected && battery.chargingWatts > 0.5 ? battery.chargingWatts : 0 }

    var body: some View {
        GeometryReader { geometry in
            let count = (chargingWatts > 0 ? 1 : 0) + 1
            let usable = max(geometry.size.width - CGFloat(count - 1) * spacing, 0)
            let unit = usable / CGFloat(ceilingWatts)
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Theme.barTrack)
                    .frame(height: focus == .headroom ? 6 : 4)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .onHover { setFocus(.headroom, $0) }
                    .help(headroomHelp)
                HStack(spacing: spacing) {
                    if chargingWatts > 0 {
                        segment(.charging, width: max(unit * CGFloat(chargingWatts), 3), height: geometry.size.height,
                                color: Theme.chargeColor(fast: battery.isFastCharging),
                                help: "Charging · \(Format.watts(chargingWatts))")
                    }
                    segment(.system, width: max(unit * CGFloat(battery.systemLoadW), 3), height: geometry.size.height,
                            color: Theme.lavender, help: "System · \(Format.watts(battery.systemLoadW))")
                }
            }
            .animation(Motion.hover, value: focus)
            .animation(Motion.reading, value: chargingWatts)
            .animation(Motion.reading, value: battery.systemLoadW)
        }
        .accessibilityElement()
        .accessibilityLabel("Power: \(Format.watts(battery.systemLoadW)) system\(chargingWatts > 0 ? ", \(Format.watts(chargingWatts)) charging" : "")")
    }

    private var headroomHelp: String {
        if battery.isExternalConnected, let cap = battery.adapterWatts {
            let free = max(0, Double(cap) - battery.chargingWatts - battery.systemLoadW)
            return "Adapter headroom · \(Format.watts(free)) of \(cap) W"
        }
        return "Comfort envelope · 45 W"
    }

    private func segment(_ target: PowerBarFocus, width: CGFloat, height: CGFloat, color: Color, help: String) -> some View {
        let isFocused = focus == target
        let isDimmed = focus != nil && !isFocused
        return RoundedRectangle(cornerRadius: 1.5, style: .continuous)
            .fill(color)
            .frame(height: isFocused ? 10 : 8)
            .opacity(isDimmed ? 0.35 : 1)
            // Tall invisible hit area so thin segments are easy to hover.
            .frame(width: width, height: height)
            .contentShape(Rectangle())
            .onHover { setFocus(target, $0) }
            .help(help)
    }

    private func setFocus(_ target: PowerBarFocus, _ hovering: Bool) {
        if hovering { focus = target } else if focus == target { focus = nil }
    }
}

@MainActor
enum AppIconCache {
    private static var cache: [String: NSImage] = [:]

    static func icon(for bundlePath: String) -> NSImage {
        if let hit = cache[bundlePath] { return hit }
        let img = NSWorkspace.shared.icon(forFile: bundlePath)
        img.size = NSSize(width: 18, height: 18)
        cache[bundlePath] = img
        return img
    }
}
