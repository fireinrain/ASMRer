import Foundation

// MARK: - Enums

enum RepeatMode: String, Codable, CaseIterable, Sendable {
    case off, all, one
}

enum PreferredAudio: String, Codable, CaseIterable, Sendable {
    case auto, mp3, flac, wav, opus, m4a, aac

    /// Priority used when `auto` is selected.
    static let priority: [PreferredAudio] = [.mp3, .flac, .wav, .opus, .m4a, .aac]
}

enum ProxyMode: String, Codable, CaseIterable, Sendable {
    case auto, system, custom, direct
}

enum ProxySource: String, Codable, Sendable {
    case system, custom, direct
}

enum ThemeName: String, Codable, CaseIterable, Sendable {
    case red, blue, green, purple, amber, pink, teal

    var accentHex: String {
        switch self {
        case .red: "#e5484d"
        case .blue: "#4f8cff"
        case .green: "#3fb27f"
        case .purple: "#a06bff"
        case .amber: "#e0a458"
        case .pink: "#f06aa8"
        case .teal: "#2fb8c0"
        }
    }
}

enum Language: String, Codable, CaseIterable, Sendable {
    case zhCN = "zh-cn"
    case zhTW = "zh-tw"
    case en
    case ja

    var label: String {
        switch self {
        case .zhCN: "简体中文"
        case .zhTW: "繁體中文"
        case .en: "English"
        case .ja: "日本語"
        }
    }
}

enum BackgroundType: String, Codable, CaseIterable, Sendable {
    case none, color, image
}

enum BackgroundFit: String, Codable, CaseIterable, Sendable {
    case cover, contain, stretch
}

enum ReviewProgress: String, Codable, CaseIterable, Sendable {
    case marked, listening, listened, replay, postponed

    var label: String {
        switch self {
        case .marked: "想听"
        case .listening: "在听"
        case .listened: "听过"
        case .replay: "重听"
        case .postponed: "搁置"
        }
    }
}

enum SortOrder: String, Codable, CaseIterable, Sendable {
    case release
    case createDate = "create_date"
    case rating
    case rateAverage = "rate_average_2dp"
    case dlCount = "dl_count"
    case price
    case reviewCount = "review_count"
    case id
    case random
}

enum DownloadStatus: String, Codable, Sendable {
    case queued, downloading, paused, completed, cancelled, failed
}

enum DownloadPreference: String, Codable, CaseIterable, Sendable {
    case all, displayed, `default`
}

enum MediaResourceKind: String, Codable, Sendable {
    case audio, video, text, image, other
}

enum MediaGroupKind: String, Codable, Sendable {
    case media, subtitle, image, other
}

enum ApiMirrorId: String, Codable, CaseIterable, Sendable {
    case auto, original, mirror100, mirror200, mirror300, custom
}

struct ApiMirror: Identifiable, Hashable, Sendable {
    let id: ApiMirrorId
    let label: String
    let url: String

    static let builtIn: [ApiMirror] = [
        ApiMirror(id: .original, label: "Original", url: "https://api.asmr.one/api/"),
        ApiMirror(id: .mirror100, label: "Mirror 100", url: "https://api.asmr-100.com/api/"),
        ApiMirror(id: .mirror200, label: "Mirror 200", url: "https://api.asmr-200.com/api/"),
        ApiMirror(id: .mirror300, label: "Mirror 300", url: "https://api.asmr-300.com/api/"),
    ]
}

// MARK: - Library

struct TagInfo: Codable, Hashable, Identifiable, Sendable {
    var id: Int
    var name: String
    var count: Int?
}

struct WorkSummary: Codable, Identifiable, Hashable, Sendable {
    var id: Int
    var title: String
    var circleName: String
    var circleId: Int?
    var coverUrl: String
    var mainCoverUrl: String
    var coverRemoteUrl: String?
    var mainCoverRemoteUrl: String?
    var tags: [String]
    var vas: [String]
    var nsfw: Bool
    var rating: Double
    var reviewCount: Int
    var dlCount: Int
    var price: Int
    var release: String
    var createDate: String
    var duration: Int
    var hasSubtitle: Bool
    var sourceId: String
    var sourceUrl: String
    var ageCategory: String
    var progress: ReviewProgress?
    var userRating: Int?
    var reviewText: String?
}

struct WorkDetail: Identifiable, Hashable, Sendable {
    var summary: WorkSummary
    var tagDetails: [TagInfo]
    var vaDetails: [TagInfo]

    var id: Int { summary.id }
    var title: String { summary.title }
}

struct SubtitleTrack: Codable, Hashable, Sendable {
    var url: String
    var remoteUrl: String
    var format: String
    var title: String
}

struct AudioTrack: Identifiable, Hashable, Sendable {
    var key: String
    var title: String
    var duration: Double
    var size: Int
    var url: String
    var remoteUrl: String
    var workId: Int
    var workTitle: String
    var coverUrl: String
    var coverRemoteUrl: String
    var folder: String
    var subtitle: SubtitleTrack?

    var id: String { key }
}

struct AudioFolder: Identifiable, Hashable, Sendable {
    var key: String
    var title: String
    var tracks: [AudioTrack]

    var id: String { key }
}

struct MediaResource: Identifiable, Hashable, Sendable {
    var key: String
    var kind: MediaResourceKind
    var title: String
    var format: String
    var size: Int
    var duration: Double
    var url: String
    var remoteUrl: String
    var folder: String
    var workId: Int
    var workTitle: String
    var subtitle: SubtitleTrack?

    var id: String { key }
}

struct MediaResourceGroup: Identifiable, Hashable, Sendable {
    var key: String
    var title: String
    var kind: MediaGroupKind
    var resources: [MediaResource]

    var id: String { key }
}

struct WorkTracks: Sendable {
    var workId: Int
    var workTitle: String
    var folders: [AudioFolder]
    var selectedFolder: String
    var groups: [MediaResourceGroup]
    var selectedGroup: String
    /// Every returned file before per-format deduplication (downloads only).
    var resources: [MediaResource] = []
}

// MARK: - Player

struct QueueItem: Codable, Identifiable, Hashable, Sendable {
    var key: String
    var workId: Int
    var workTitle: String
    var trackTitle: String
    var url: String
    var remoteUrl: String
    var duration: Double
    var coverUrl: String
    var coverRemoteUrl: String
    var folder: String
    var sourceId: String
    var mediaKind: String?
    var subtitle: SubtitleTrack?

    var id: String { key }
}

struct QueueState: Codable, Sendable {
    var items: [QueueItem] = []
    var index: Int = -1
}

struct PlayerState: Sendable {
    var playing = false
    var loading = false
    var position: Double = 0
    var duration: Double = 0
    var volume: Double = 80
    var speed: Double = 1
    var repeatMode: RepeatMode = .off
    var shuffle = false
    var index = -1
    var queueLength = 0
    var current: QueueItem?
    var error: String?
}

// MARK: - Social / account

struct UserInfo: Codable, Hashable, Sendable {
    var loggedIn: Bool
    var name: String
    var group: String
    var recommenderUuid: String
    var isGuest: Bool
}

struct ReviewState: Codable, Hashable, Sendable {
    var workId: Int
    var rating: Int?
    var reviewText: String
    var progress: ReviewProgress?
    var hasReview: Bool
}

struct PlaylistSummary: Codable, Identifiable, Hashable, Sendable {
    var id: String
    var name: String
    var description: String
    var count: Int
    var privacy: Int
    var latestWorkId: Int?
    var system: Bool
}

struct HistoryEntry: Codable, Identifiable, Hashable, Sendable {
    var work: WorkSummary
    var trackTitle: String
    var playedAt: Double

    var id: String { "\(work.id)-\(playedAt)" }
}

// MARK: - Downloads / local

struct DownloadTask: Identifiable, Hashable, Codable, Sendable {
    var id: String
    var workId: Int
    var title: String
    var coverUrl: String
    var status: DownloadStatus
    var filesTotal: Int
    var filesDone: Int
    var bytesTotal: Int64
    var bytesDone: Int64
    var folder: String
    var error: String?
    var startedAt: Double
    var finishedAt: Double?
}

struct LocalWork: Identifiable, Hashable, Sendable {
    var workId: Int
    var title: String
    var circleName: String
    var sourceId: String?
    var coverUrl: String
    var directory: String
    var trackCount: Int
    var bytes: Int64
    var downloadedAt: Double

    var id: Int { workId }
}

// MARK: - Stats

struct StatsWorkEntry: Codable, Hashable, Sendable {
    var workId: Int
    var title: String
    var circle: String
    var coverUrl: String
    var coverRemoteUrl: String?
    var seconds: Double
    var plays: Int
}

struct StatsNamedEntry: Codable, Hashable, Sendable {
    var name: String
    var seconds: Double
    var plays: Int
}

struct StatsDayEntry: Codable, Hashable, Sendable {
    var day: String
    var seconds: Double
}

struct ListeningStats: Codable, Sendable {
    var totalSeconds: Double = 0
    var totalPlays: Int = 0
    var workCount: Int = 0
    var trackCount: Int = 0
    var circleCount: Int = 0
    var vaCount: Int = 0
    var activeDays: Int = 0
    var streak: Int = 0
    var favoriteCount: Int = 0
    var firstPlayedAt: Double?
    var updatedAt: Double = 0
    var days: [StatsDayEntry] = []
    var topWorks: [StatsWorkEntry] = []
    var topCircles: [StatsNamedEntry] = []
    var topVas: [StatsNamedEntry] = []
}

// MARK: - Work list

enum WorksMode: String, Sendable {
    case latest, popular, recommend, random, search, favorites, history, playlist, similar
}

struct WorkListResult: Sendable {
    var works: [WorkSummary]
    var page: Int
    var pageSize: Int
    var total: Int
    var mode: WorksMode
}

struct SearchParams: Equatable, Sendable {
    var keyword = ""
    var tags: [String] = []
    var greyTags: [String] = []
    var circle = ""
    var va = ""
    var age = ""
    var order: SortOrder = .release
    var asc = false
    var subtitle = false
}

struct CatalogResult: Sendable {
    var tags: [BrowseEntry] = []
    var circles: [BrowseEntry] = []
    var vas: [BrowseEntry] = []
}

struct BrowseEntry: Identifiable, Hashable, Sendable {
    var id: String
    var name: String
    var count: Int
}

// MARK: - Formatting helpers

enum Format {
    static func duration(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds > 0 else { return "0:00" }
        let total = Int(seconds)
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 { return String(format: "%d:%02d:%02d", h, m, s) }
        return String(format: "%d:%02d", m, s)
    }

    static func count(_ value: Int) -> String {
        guard value > 0 else { return "0" }
        if value >= 10_000 {
            let tenThousands = Double(value) / 10_000
            return value >= 100_000
                ? String(format: "%.0f万", tenThousands)
                : String(format: "%.1f万", tenThousands)
        }
        return String(value)
    }

    static func bytes(_ bytes: Int64) -> String {
        guard bytes > 0 else { return "" }
        let units = ["B", "KB", "MB", "GB", "TB"]
        var value = Double(bytes)
        var unit = 0
        while value >= 1024, unit < units.count - 1 {
            value /= 1024
            unit += 1
        }
        return unit == 0 || value >= 10
            ? String(format: "%.0f %@", value, units[unit])
            : String(format: "%.1f %@", value, units[unit])
    }

    static func date(_ value: String) -> String {
        guard !value.isEmpty else { return "" }
        if let date = ISO8601DateFormatter().date(from: value) {
            let f = DateFormatter()
            f.dateFormat = "yyyy-MM-dd"
            return f.string(from: date)
        }
        return String(value.prefix(10))
    }

    static func truncate(_ text: String, _ max: Int) -> String {
        text.count > max ? String(text.prefix(max - 1)) + "…" : text
    }
}
