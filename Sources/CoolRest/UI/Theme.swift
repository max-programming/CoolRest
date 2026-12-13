import AppKit
import CoreText
import SwiftUI

enum Theme {
    static let text1 = adaptive(light: 0x1D1D22, dark: 0xF5F5F7)
    static let text2 = adaptive(light: 0x1D1D22, dark: 0xEBEBF5, lightAlpha: 0.72, darkAlpha: 0.62)
    static let text3 = adaptive(light: 0x1D1D22, dark: 0xEBEBF5, lightAlpha: 0.58, darkAlpha: 0.42)
    static let separator = adaptive(light: 0x000000, dark: 0xFFFFFF, lightAlpha: 0.12, darkAlpha: 0.08)
    static let fill = adaptive(light: 0x000000, dark: 0xFFFFFF, lightAlpha: 0.06, darkAlpha: 0.08)
    static let hover = fill
    static let subtleFill = adaptive(light: 0x000000, dark: 0xFFFFFF, lightAlpha: 0.04, darkAlpha: 0.04)
    static let barTrack = adaptive(light: 0x000000, dark: 0xFFFFFF, lightAlpha: 0.06, darkAlpha: 0.06)
    static let onPrimary = adaptive(light: 0xFAFAFC, dark: 0x0B0D12)
    static let windowBackground = adaptive(light: 0xF5F5F7, dark: 0x1E1E21)
    static let popoverBackground = adaptive(light: 0xF5F5F7, dark: 0x202024)
    static let snapshotBackground = adaptive(light: 0xE5E7EB, dark: 0x0B0D12)
    /// Node chips in the power-flow strip: a touch heavier than `fill` so they sit above the track.
    static let chip = adaptive(light: 0x000000, dark: 0xFFFFFF, lightAlpha: 0.055, darkAlpha: 0.09)
    static let chipStroke = adaptive(light: 0x000000, dark: 0xFFFFFF, lightAlpha: 0.08, darkAlpha: 0.10)
    /// Tints over macOS 27 Clear Liquid Glass so text contrast stays crisp on any wallpaper.
    static let popoverTint = adaptive(light: 0xF5F5F7, dark: 0x202024, lightAlpha: 0.78, darkAlpha: 0.78)

    static let cool = adaptive(light: 0x126B8D, dark: 0x6EC7ED)
    static let cyan = adaptive(light: 0x096D75, dark: 0x7DDBE0)
    static let lavender = adaptive(light: 0x704CB0, dark: 0xB599F0)
    static let slate = adaptive(light: 0x4C627D, dark: 0xABC2E0)
    static let amber = adaptive(light: 0x966000, dark: 0xFFB224)
    static let red = adaptive(light: 0xC52D24, dark: 0xFF453A)
    static let softRed = adaptive(light: 0xBA3028, dark: 0xFF6961)

    /// Color for charge power: amber once it crosses the fast-charge threshold.
    static func chargeColor(fast: Bool) -> Color { fast ? amber : cool }

    static func thermalColor(for level: ThermalLevel) -> Color {
        switch level {
        case .cool: return cool
        case .warm: return amber
        case .hot: return red
        }
    }

    static func adaptive(light: UInt32, dark: UInt32, lightAlpha: CGFloat = 1, darkAlpha: CGFloat = 1) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            let rgb = isDark ? dark : light
            return NSColor(
                srgbRed: CGFloat((rgb >> 16) & 0xFF) / 255,
                green: CGFloat((rgb >> 8) & 0xFF) / 255,
                blue: CGFloat(rgb & 0xFF) / 255,
                alpha: isDark ? darkAlpha : lightAlpha
            )
        })
    }

    static let popoverWidth: CGFloat = 400
    static let inset: CGFloat = 16

    // Exact WhatThePort 3-size, 2-weight Geist type scale
    static let display = Font.custom("GeistMono-Medium", fixedSize: 28)
    static let displaySans = Font.custom("Geist-Medium", fixedSize: 28)
    static let body = Font.custom("Geist-Regular", fixedSize: 13)
    static let bodyMedium = Font.custom("Geist-Medium", fixedSize: 13)
    static let caption = Font.custom("Geist-Regular", fixedSize: 11)
    static let captionMedium = Font.custom("Geist-Medium", fixedSize: 11)
    static let mono = Font.custom("GeistMono-Regular", fixedSize: 13)
    static let monoMedium = Font.custom("GeistMono-Medium", fixedSize: 13)
    static let monoCaption = Font.custom("GeistMono-Regular", fixedSize: 11)
    static let monoCaptionMedium = Font.custom("GeistMono-Medium", fixedSize: 11)
}

/// Motion tokens. Every animation in the app comes from here so the feel stays consistent.
enum Motion {
    /// Hover, dimming, segment lift: near-imperceptible, used tens of times a day.
    static let hover = Animation.easeOut(duration: 0.12)
    /// Page pushes and mode changes inside the popover.
    static let page = Animation.snappy(duration: 0.24)
    /// Rolling numbers. Critically damped and settles in well under the 2–10 s sample
    /// interval, so the display link stops between samples.
    static let reading = Animation.spring(response: 0.6, dampingFraction: 1)
    /// Disclosure / expand.
    static let expand = Animation.snappy(duration: 0.2)

    /// Reduce Motion swaps movement for a short cross-fade.
    static func resolve(_ animation: Animation, reduceMotion: Bool) -> Animation {
        reduceMotion ? .easeInOut(duration: 0.15) : animation
    }
}

@MainActor
enum FontLoader {
    private static var registered = false

    static func registerBundledFonts() {
        guard !registered else { return }
        registered = true
        let bundled = Bundle.main.resourceURL?.appendingPathComponent("Fonts")
        let source = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // UI
            .deletingLastPathComponent() // CoolRest
            .deletingLastPathComponent() // Sources
            .deletingLastPathComponent() // package root
            .appendingPathComponent("Resources/Fonts")
        for directory in [bundled, source].compactMap({ $0 }) {
            guard let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else {
                continue
            }
            let fonts = files.filter { $0.pathExtension == "ttf" }
            guard !fonts.isEmpty else { continue }
            for font in fonts {
                CTFontManagerRegisterFontsForURL(font as CFURL, .process, nil)
            }
            return
        }
    }

    static func nsFont(_ name: String, size: CGFloat) -> NSFont {
        NSFont(name: name, size: size) ?? .monospacedDigitSystemFont(ofSize: size, weight: .medium)
    }
}

enum Format {
    static let megabyte: Double = 1_048_576
    static let gigabyte: Double = 1_073_741_824

    static func temperatureParts(_ tempC: Double, fahrenheit: Bool = Preferences.currentUseFahrenheit) -> (number: String, unit: String) {
        if tempC <= 0 { return ("--", fahrenheit ? "°F" : "°C") }
        let value = fahrenheit ? (tempC * 9.0 / 5.0 + 32.0) : tempC
        return (String(format: "%.1f", value), fahrenheit ? "°F" : "°C")
    }

    static func temperature(_ tempC: Double, fahrenheit: Bool = Preferences.currentUseFahrenheit) -> String {
        let p = temperatureParts(tempC, fahrenheit: fahrenheit)
        return "\(p.number)\(p.unit)"
    }

    static func temperatureRounded(_ tempC: Double, fahrenheit: Bool = Preferences.currentUseFahrenheit) -> String {
        if tempC <= 0 { return "--°" }
        let value = fahrenheit ? (tempC * 9.0 / 5.0 + 32.0) : tempC
        return "\(Int(value.rounded()))°"
    }

    static func watts(_ value: Double) -> String {
        let absVal = abs(value)
        if absVal >= 10 {
            return "\(Int(absVal.rounded())) W"
        }
        return String(format: "%.1f W", absVal)
    }

    static func bytes(_ value: UInt64) -> String {
        let gb = Double(value) / gigabyte
        if gb >= 1.0 {
            let text = String(format: "%.1f", gb)
            return (text.hasSuffix(".0") ? String(text.dropLast(2)) : text) + " GB"
        }
        let mb = Double(value) / megabyte
        return "\(Int(mb.rounded())) MB"
    }

    static func percent(_ value: Double) -> String {
        if value <= 0 { return "0%" }
        if value < 10 { return String(format: "%.1f%%", value) }
        return "\(Int(value.rounded()))%"
    }

    static func uptime(_ interval: TimeInterval) -> String {
        let totalMinutes = Int(interval / 60)
        let days = totalMinutes / (60 * 24)
        let hours = (totalMinutes % (60 * 24)) / 60
        let mins = totalMinutes % 60
        if days > 0 { return "\(days)d \(hours)h" }
        if hours > 0 { return "\(hours)h \(mins)m" }
        return "\(max(1, mins))m"
    }

    static func minutes(_ mins: Int) -> String {
        let h = mins / 60
        let m = mins % 60
        if h > 0 { return "\(h)h \(m)m" }
        return "\(m)m"
    }
}
