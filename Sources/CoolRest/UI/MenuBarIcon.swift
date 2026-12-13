import AppKit
import SwiftUI

/// A 5×5 dot-matrix glyph. `#` is lit in ink, `a` amber, `r` red, `.` unlit.
struct DotGlyph: Equatable, Sendable {
    let rows: [String]

    /// Resting identity: the two-dot colon.
    static let colon = DotGlyph(rows: [".....", "..#..", ".....", "..#..", "....."])
    static let idle = DotGlyph(rows: [".....", ".....", ".....", ".....", "....."])
    static let bolt = DotGlyph(rows: ["...#.", "..#..", ".###.", "..#..", ".#..."])
    static let fastBolt = DotGlyph(rows: ["...a.", "..a..", ".aaa.", "..a..", ".a..."])
    /// Solid block with the colon punched out: amber when warm, red when hot.
    static let warm = DotGlyph(rows: ["aaaaa", "aa.aa", "aaaaa", "aa.aa", "aaaaa"])
    static let hot = DotGlyph(rows: ["rrrrr", "rr.rr", "rrrrr", "rr.rr", "rrrrr"])
    static let flame = DotGlyph(rows: ["..#..", ".##..", ".###.", "##.##", ".###."])
    static let bell = DotGlyph(rows: ["..#..", ".###.", ".###.", "#####", "..#.."])
    static let gauge = DotGlyph(rows: [".....", ".###.", "#...#", "#.#.#", "..#.."])
    static let question = DotGlyph(rows: [".###.", "#...#", "..##.", ".....", "..#.."])
    static let stack = DotGlyph(rows: [".###.", ".....", ".###.", ".....", ".###."])

    /// "Classic loading": a dot arc chasing round the grid.
    static let loading: [DotGlyph] = [
        DotGlyph(rows: [".###.", "....#", "....#", ".....", "....."]),
        DotGlyph(rows: ["...#.", "....#", "....#", "....#", "...#."]),
        DotGlyph(rows: [".....", ".....", "....#", "....#", ".###."]),
        DotGlyph(rows: [".....", ".....", "#....", "#....", ".###."]),
        DotGlyph(rows: [".#...", "#....", "#....", "#....", ".#..."]),
        DotGlyph(rows: [".###.", "#....", "#....", ".....", "....."]),
    ]

    func dot(row: Int, column: Int) -> Character {
        let line = Array(rows[row])
        return column < line.count ? line[column] : "."
    }

    /// Any colored dot makes the glyph a signal rather than a resting icon.
    var isSignal: Bool { rows.joined().contains { $0 == "a" || $0 == "r" } }

    /// The glyph that sums up the Mac's state for the menu bar.
    static func status(level: ThermalLevel, isCharging: Bool, isFastCharging: Bool) -> DotGlyph {
        switch level {
        case .hot: return .hot
        case .warm: return .warm
        case .cool:
            if isFastCharging { return .fastBolt }
            if isCharging { return .bolt }
            return .colon
        }
    }
}

/// SwiftUI rendering of a dot glyph.
struct DotGridView: View {
    let glyph: DotGlyph
    var size: CGFloat = 64
    var color: Color = Theme.text1
    var unlitOpacity: Double = 0.12

    var body: some View {
        let pitch = size / 5
        Canvas { context, _ in
            for row in 0..<5 {
                for column in 0..<5 {
                    let rect = CGRect(x: CGFloat(column) * pitch + pitch * 0.16,
                                      y: CGFloat(row) * pitch + pitch * 0.16,
                                      width: pitch * 0.68, height: pitch * 0.68)
                    let fill: Color
                    switch glyph.dot(row: row, column: column) {
                    case "a": fill = Theme.amber
                    case "r": fill = Theme.red
                    case "#": fill = color
                    default: fill = color.opacity(unlitOpacity)
                    }
                    context.fill(Path(ellipseIn: rect), with: .color(fill))
                }
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// Plays dot glyph frames with a hard cut every 150 ms. Holds the first frame under Reduce Motion.
struct DotSpinner: View {
    var frames: [DotGlyph] = DotGlyph.loading
    var size: CGFloat = 12
    var color: Color = Theme.text1
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.15)) { timeline in
            let index = reduceMotion ? 0 : Int(timeline.date.timeIntervalSinceReferenceDate / 0.15) % frames.count
            DotGridView(glyph: frames[index], size: size, color: color, unlitOpacity: 0.1)
        }
    }
}

/// Draws the menu bar icon: a 5×5 dot grid, optionally followed by a GeistMono readout.
/// Resting glyphs are template images so they follow the menu bar's appearance and highlight;
/// colored signal glyphs (fast charge, warm, hot) draw in color.
@MainActor
enum MenuBarIcon {
    static func image(
        tempC: Int,
        watts: Int,
        isCharging: Bool,
        isFastCharging: Bool,
        level: ThermalLevel,
        style: Preferences.MenuBarStyle,
        useFahrenheit: Bool
    ) -> NSImage {
        let glyph = DotGlyph.status(level: level, isCharging: isCharging, isFastCharging: isFastCharging)
        let text: String? = {
            switch style {
            case .dotOnly:
                return nil
            case .dotAndTemp:
                return Format.temperatureRounded(Double(tempC), fahrenheit: useFahrenheit)
            case .dotAndTempWatts:
                let t = Format.temperatureRounded(Double(tempC), fahrenheit: useFahrenheit)
                return "\(t) \(isCharging ? "+" : "")\(watts)W"
            }
        }()
        return image(glyph: glyph, text: text)
    }

    static func image(glyph: DotGlyph, text: String?) -> NSImage {
        let height: CGFloat = 18
        let gridSize: CGFloat = 16
        let font = FontLoader.nsFont("GeistMono-Medium", size: 13)
        let textWidth = text.map { ceil(($0 as NSString).size(withAttributes: [.font: font]).width) } ?? 0
        let width = gridSize + (text == nil ? 0 : 5 + textWidth)
        let isSignal = glyph.isSignal

        let image = NSImage(size: NSSize(width: width, height: height), flipped: true) { _ in
            let isDark = NSAppearance.currentDrawing().bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let pitch = gridSize / 5
            let originY = (height - gridSize) / 2
            for row in 0..<5 {
                for column in 0..<5 {
                    let rect = CGRect(x: CGFloat(column) * pitch + pitch * 0.12,
                                      y: originY + CGFloat(row) * pitch + pitch * 0.12,
                                      width: pitch * 0.76, height: pitch * 0.76)
                    let color: NSColor
                    switch glyph.dot(row: row, column: column) {
                    case "a":
                        color = isDark ? NSColor(srgbRed: 1, green: 0.70, blue: 0.14, alpha: 1)
                                       : NSColor(srgbRed: 0.886, green: 0.604, blue: 0, alpha: 1)
                    case "r":
                        color = isDark ? NSColor(srgbRed: 1, green: 0.27, blue: 0.23, alpha: 1)
                                       : NSColor(srgbRed: 0.85, green: 0.18, blue: 0.14, alpha: 1)
                    case "#":
                        color = isSignal ? .labelColor : .black
                    default:
                        // Unlit dots only show when the grid is saying something; at rest the
                        // icon is just its lit dots, like other menu bar icons.
                        guard isSignal else { continue }
                        color = isDark ? NSColor(white: 0.22, alpha: 1) : NSColor(white: 0, alpha: 0.85)
                    }
                    color.setFill()
                    NSBezierPath(ovalIn: rect).fill()
                }
            }
            if let text {
                let attributes: [NSAttributedString.Key: Any] = [
                    .font: font,
                    .foregroundColor: isSignal ? NSColor.labelColor : NSColor.black
                ]
                let size = (text as NSString).size(withAttributes: attributes)
                (text as NSString).draw(at: CGPoint(x: gridSize + 5, y: (height - size.height) / 2), withAttributes: attributes)
            }
            return true
        }
        image.isTemplate = !isSignal
        return image
    }
}
