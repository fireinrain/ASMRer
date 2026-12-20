import SwiftUI

enum Tab: String, CaseIterable, Identifiable {
    case recommend, latest, popular, search, favorites, playlists, random, history, local, downloads, stats

    var id: String { rawValue }

    /// Simplified Chinese source label (the i18n key).
    var label: String {
        switch self {
        case .recommend: "推荐"
        case .latest: "最新"
        case .popular: "热门"
        case .search: "搜索"
        case .favorites: "收藏"
        case .playlists: "列表"
        case .random: "随心听"
        case .history: "历史"
        case .local: "本地"
        case .downloads: "下载"
        case .stats: "统计"
        }
    }
}

enum ToastKind {
    case info, success, error

    var color: Color {
        switch self {
        case .info: Theme.textMuted
        case .success: Theme.success
        case .error: Theme.danger
        }
    }
}

struct ToastEntry: Identifiable {
    let id = UUID()
    var message: String
    var kind: ToastKind
}

struct ListState {
    var works: [WorkSummary] = []
    var page = 0
    var pageSize = 20
    var total = 0
    var loading = false
    var error: String?
    var loaded = false

    var hasMore: Bool { works.count < total }
}

struct DetailPayload {
    var work: WorkDetail
    var tracks: WorkTracks
    var favorite: Bool
    var review: ReviewState
}

struct FavoriteTarget: Identifiable {
    var workId: Int
    var title: String
    var coverUrl: String
    var review: ReviewState

    var id: Int { workId }
}

struct PlaylistEditorRequest: Identifiable {
    var playlist: PlaylistSummary?
    var workId: Int?

    var id: String { playlist?.id ?? "new-\(workId ?? 0)" }

    var isNew: Bool { playlist == nil }
}

struct ConfirmRequest: Identifiable {
    enum Kind {
        case deletePlaylist(PlaylistSummary)
        case deleteLocal(LocalWork)
        case resetStats
    }

    let id = UUID()
    var title: String
    var message: String
    var confirmLabel: String
    var kind: Kind
}

struct SubtitleCueState {
    var cues: [SubtitleCue] = []
    var loading = false
    var error: String?
    var sourceTitle = ""
    var loadedFor: String = ""
}
