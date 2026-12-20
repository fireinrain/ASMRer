import Foundation

/// Every user-facing preference, mirroring the original extension's
/// `asmrOne.*` configuration keys.
struct AppSettings: Codable, Equatable, Sendable {
    var proxy = ""
    var proxyMode: ProxyMode = .auto
    var forceCustomProxy = false
    var apiMirror: ApiMirrorId = .auto
    var apiBaseUrl = "https://api.asmr-200.com/api/"
    var pageSize = 20
    var preferredAudio: PreferredAudio = .auto
    var preferSoundEffect = false
    var autoNext = true
    var defaultVolume = 80.0
    var defaultSpeed = 1.0
    var hideNsfw = false
    var showStatusBar = true
    var subtitles = true
    var subtitleStatusBar = true
    var subtitleColor = "#e0e0e0"
    var subtitleHighlightColor = ""
    var subtitleFontSize = 11.0
    var subtitleTextOpacity = 100.0
    var subtitleBackgroundOpacity = 100.0
    var subtitleBackgroundSync = false
    var downloadDir = ""
    var downloadPreference: DownloadPreference = .default
    var downloadLimit = "10GB"
    var cacheLimit = "2GB"
    var theme: ThemeName = .red
    var appearance: AppearanceMode = .light
    var language: Language = .zhCN
    var dlsiteReviews = false
    var dlsiteTranslate = false
    var dlsiteTranslateMode = "manual"
    var backgroundType: BackgroundType = .none
    var backgroundColor = "#1e1e1e"
    var backgroundImage = ""
    var backgroundOpacity = 40.0
    var backgroundFit: BackgroundFit = .cover
    var backgroundPositionX = 50.0
    var backgroundPositionY = 50.0
    var backgroundZoom = 1.0
    var requestTimeout = 30000.0

    init() {}

    // Tolerant decoding: unknown / missing keys fall back to defaults.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = AppSettings()
        func value<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T {
            (try? c.decode(T.self, forKey: key)) ?? fallback
        }
        proxy = value(.proxy, d.proxy)
        proxyMode = value(.proxyMode, d.proxyMode)
        forceCustomProxy = value(.forceCustomProxy, d.forceCustomProxy)
        apiMirror = value(.apiMirror, d.apiMirror)
        apiBaseUrl = value(.apiBaseUrl, d.apiBaseUrl)
        pageSize = value(.pageSize, d.pageSize)
        preferredAudio = value(.preferredAudio, d.preferredAudio)
        preferSoundEffect = value(.preferSoundEffect, d.preferSoundEffect)
        autoNext = value(.autoNext, d.autoNext)
        defaultVolume = value(.defaultVolume, d.defaultVolume)
        defaultSpeed = value(.defaultSpeed, d.defaultSpeed)
        hideNsfw = value(.hideNsfw, d.hideNsfw)
        showStatusBar = value(.showStatusBar, d.showStatusBar)
        subtitles = value(.subtitles, d.subtitles)
        subtitleStatusBar = value(.subtitleStatusBar, d.subtitleStatusBar)
        subtitleColor = value(.subtitleColor, d.subtitleColor)
        subtitleHighlightColor = value(.subtitleHighlightColor, d.subtitleHighlightColor)
        subtitleFontSize = value(.subtitleFontSize, d.subtitleFontSize)
        subtitleTextOpacity = value(.subtitleTextOpacity, d.subtitleTextOpacity)
        subtitleBackgroundOpacity = value(.subtitleBackgroundOpacity, d.subtitleBackgroundOpacity)
        subtitleBackgroundSync = value(.subtitleBackgroundSync, d.subtitleBackgroundSync)
        downloadDir = value(.downloadDir, d.downloadDir)
        downloadPreference = value(.downloadPreference, d.downloadPreference)
        downloadLimit = value(.downloadLimit, d.downloadLimit)
        cacheLimit = value(.cacheLimit, d.cacheLimit)
        theme = value(.theme, d.theme)
        appearance = value(.appearance, d.appearance)
        language = value(.language, d.language)
        dlsiteReviews = value(.dlsiteReviews, d.dlsiteReviews)
        dlsiteTranslate = value(.dlsiteTranslate, d.dlsiteTranslate)
        dlsiteTranslateMode = value(.dlsiteTranslateMode, d.dlsiteTranslateMode)
        backgroundType = value(.backgroundType, d.backgroundType)
        backgroundColor = value(.backgroundColor, d.backgroundColor)
        backgroundImage = value(.backgroundImage, d.backgroundImage)
        backgroundOpacity = value(.backgroundOpacity, d.backgroundOpacity)
        backgroundFit = value(.backgroundFit, d.backgroundFit)
        backgroundPositionX = value(.backgroundPositionX, d.backgroundPositionX)
        backgroundPositionY = value(.backgroundPositionY, d.backgroundPositionY)
        backgroundZoom = value(.backgroundZoom, d.backgroundZoom)
        requestTimeout = value(.requestTimeout, d.requestTimeout)
    }
}

/// Resolves where the app keeps its data and persists settings / state.
enum AppPaths {
    /// One-time migration helper: the app used to be called by another name.
    /// The old folder is only read to move existing settings / history over.
    private static func directory(_ search: FileManager.SearchPathDirectory) -> URL {
        let base = FileManager.default.urls(for: search, in: .userDomainMask)[0]
        let url = base.appendingPathComponent("ASMRer", isDirectory: true)
        let legacy = base.appendingPathComponent("Lisentme", isDirectory: true)
        if !FileManager.default.fileExists(atPath: url.path),
           FileManager.default.fileExists(atPath: legacy.path) {
            try? FileManager.default.moveItem(at: legacy, to: url)
        }
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static let support: URL = directory(.applicationSupportDirectory)

    static let caches: URL = directory(.cachesDirectory)

    static let settings = support.appendingPathComponent("settings.json")
    static let state = support.appendingPathComponent("state.json")
    static let stats = support.appendingPathComponent("stats.json")
    static let history = support.appendingPathComponent("history.json")
    static let token = support.appendingPathComponent("token")
    static let mediaCache = caches.appendingPathComponent("media")
    static let imageCache = caches.appendingPathComponent("images")
}
