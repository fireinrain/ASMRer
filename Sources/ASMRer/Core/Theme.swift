import SwiftUI

extension Color {
    init(hex: String) {
        var value = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.hasPrefix("#") { value.removeFirst() }
        if value.count == 3 {
            value = value.map { "\($0)\($0)" }.joined()
        }
        var number: UInt64 = 0
        Scanner(string: value).scanHexInt64(&number)
        let r = Double((number >> 16) & 0xFF) / 255
        let g = Double((number >> 8) & 0xFF) / 255
        let b = Double(number & 0xFF) / 255
        self.init(.sRGB, red: r, green: g, blue: b, opacity: 1)
    }
}

enum AppearanceMode: String, Codable, CaseIterable, Sendable {
    case light
    case dark

    var isDark: Bool { self == .dark }
}

/// Visual tokens of the player, tuned to the Apple Music inspired design:
/// white panels on a soft lavender page, a pink accent and hairline borders.
struct Theme {
    var name: ThemeName

    var accent: Color { Color(hex: name.accentHex) }

    /// Set from `AppSettings.appearance` on load and on change.
    nonisolated(unsafe) static var appearance: AppearanceMode = .light
    /// Set from `AppSettings.theme` on load and on change.
    nonisolated(unsafe) static var accentName: ThemeName = .red

    static var isDark: Bool { appearance.isDark }
    /// The current accent, so views never fall back to the system blue.
    static var accentColor: Color { Color(hex: accentName.accentHex) }

    // MARK: Base surfaces

    /// Page behind the floating panels.
    static var background: Color {
        isDark ? Color(hex: "#131315") : Color(hex: "#F3F0FA")
    }
    /// Panels / sheets.
    static var backgroundSecondary: Color {
        isDark ? Color(hex: "#202023") : Color(hex: "#FFFFFF")
    }
    static var panel: Color {
        isDark ? Color(hex: "#202023") : Color(hex: "#FFFFFF")
    }

    // MARK: Text

    static var textPrimary: Color {
        isDark ? Color(hex: "#F2F2F7") : Color(hex: "#1C1C1E")
    }
    static var textSecondary: Color {
        isDark ? Color(hex: "#B0B0B8") : Color(hex: "#636366")
    }
    static var textMuted: Color {
        isDark ? Color(hex: "#7C7C84") : Color(hex: "#8E8E93")
    }

    // MARK: Lines / fills

    static var border: Color {
        isDark ? Color.white.opacity(0.08) : Color.black.opacity(0.08)
    }
    static var borderStrong: Color {
        isDark ? Color.white.opacity(0.16) : Color.black.opacity(0.16)
    }
    static var card: Color {
        isDark ? Color.white.opacity(0.04) : Color.black.opacity(0.03)
    }
    static var cardHover: Color {
        isDark ? Color.white.opacity(0.08) : Color.black.opacity(0.06)
    }

    // MARK: App shell

    /// Left navigation rail.
    static var sidebar: Color {
        isDark ? Color(hex: "#18181A") : Color(hex: "#FFFFFF")
    }
    /// Main scrolling canvas.
    static var canvas: Color {
        isDark ? Color(hex: "#202023") : Color(hex: "#FFFFFF")
    }
    /// Bottom now-playing bar.
    static var playerBar: Color {
        isDark ? Color(hex: "#1A1A1C") : Color(hex: "#FFFFFF")
    }
    /// Selected navigation row.
    static var selectionFill: Color {
        accentColor.opacity(isDark ? 0.22 : 0.11)
    }
    /// Hovered navigation row.
    static var rowHover: Color {
        isDark ? Color.white.opacity(0.06) : Color.black.opacity(0.045)
    }
    /// Soft card surface used by browse tiles and album cells.
    static var tile: Color {
        isDark ? Color.white.opacity(0.05) : Color.black.opacity(0.045)
    }
    /// Hairline used inside the shell.
    static var hairline: Color {
        isDark ? Color.white.opacity(0.07) : Color.black.opacity(0.07)
    }

    static let danger = Color(hex: "#e5484d")
    static let warning = Color(hex: "#e0a458")
    static let success = Color(hex: "#3fb27f")

    var accentSoft: Color { accent.opacity(0.16) }
    var accentBorder: Color { accent.opacity(0.45) }
}
