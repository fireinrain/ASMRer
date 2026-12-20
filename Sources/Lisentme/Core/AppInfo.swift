import Foundation

/// Application identity shown in the About panel and used for version checks.
enum AppInfo {
    static let name = "Lisentme"
    /// Bundled builds get this from Info.plist; `swift run` falls back.
    static let version =
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.0"
    static let author = "fireinrain"
    static let copyright = "© 2026 fireinrain"
    /// Development period, shown in the About panel.
    static let developmentPeriod = "2026"
    static let tagline = "ASMR.ONE 桌面播放器"
}
