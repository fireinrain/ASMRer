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

/// Visual tokens of the player. Light is the default; the original
/// webview-inspired dark palette is still available in the settings.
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

    static var background: Color {
        isDark ? Color(hex: "#1e1e1e") : Color(hex: "#f4f4f6")
    }
    static var backgroundSecondary: Color {
        isDark ? Color(hex: "#252526") : Color(hex: "#ffffff")
    }
    static var panel: Color {
        isDark ? Color(hex: "#252526") : Color(hex: "#ffffff")
    }
    static var textPrimary: Color {
        isDark ? Color(hex: "#e6e6e6") : Color(hex: "#1f1f22")
    }
    static var textSecondary: Color {
        isDark ? Color(hex: "#a8a8a8") : Color(hex: "#5a5a60")
    }
    static var textMuted: Color {
        isDark ? Color(hex: "#707070") : Color(hex: "#8a8a90")
    }
    static var border: Color {
        isDark ? Color.white.opacity(0.08) : Color.black.opacity(0.10)
    }
    static var borderStrong: Color {
        isDark ? Color.white.opacity(0.14) : Color.black.opacity(0.20)
    }
    static var card: Color {
        isDark ? Color.white.opacity(0.035) : Color.black.opacity(0.035)
    }
    static var cardHover: Color {
        isDark ? Color.white.opacity(0.07) : Color.black.opacity(0.07)
    }
    static let danger = Color(hex: "#e5484d")
    static let warning = Color(hex: "#e0a458")
    static let success = Color(hex: "#3fb27f")

    var accentSoft: Color { accent.opacity(0.16) }
    var accentBorder: Color { accent.opacity(0.45) }
}
