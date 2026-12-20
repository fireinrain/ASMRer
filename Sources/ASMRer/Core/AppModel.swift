import AppKit
import Combine
import Foundation
import SwiftUI

enum ToastKindName: String { case info, success, error }

/// Central application state, replacing the extension's Router + webview state.
/// Owns services (API, proxy, media server, player, store, downloads) and every
/// piece of UI state that used to live in the React app.
@MainActor
final class AppModel: ObservableObject {
    // Services
    let http = HTTPClient()
    lazy var api: APIClient = {
        let client = APIClient(http: http)
        client.onNetworkFailure = { [weak self] in self?.proxy.noteRequestFailure() }
        return client
    }()
    let proxy = ProxyResolver()
    let media = MediaServer()
    let player = PlayerController()
    let store = Store()
    let downloads = DownloadManager()

    // Bootstrap
    @Published var settings = AppSettings()
    @Published var booted = false
    @Published var booting = true
    @Published var bootError: String?

    // Navigation
    @Published var tab: Tab = .recommend
    @Published var lists: [Tab: ListState] = [:]
    @Published var latestOrder: SortOrder = .release
    @Published var latestAsc = false
    @Published var detailStack: [DetailPayload] = []
    @Published var detailLoading = false
    @Published var detailError: String?

    // Account / network
    @Published var user = UserInfo(
        loggedIn: false, name: "guest", group: "guest", recommenderUuid: "", isGuest: true
    )
    @Published var hasStoredToken = false
    @Published var proxyResolution: ProxyResolution?
    @Published var apiMirrorProbes: [ApiMirrorProbe] = []
    @Published var mirrorProbing = false

    // Social
    @Published var favoriteIds: Set<Int> = []
    @Published var favoriteCount = 0
    @Published var playlists: [PlaylistSummary] = []
    @Published var selectedPlaylist: PlaylistSummary?
    @Published var playlistWorks = ListState()
    @Published var historyEntries: [HistoryEntry] = []
    @Published var favoriteFilter: ReviewProgress?
    @Published var randomWork: WorkSummary?
    @Published var randomLoading = false
    @Published var randomError: String?

    // Search
    @Published var searchDraft = SearchParams()
    @Published var searchCommitted = SearchParams()
    @Published var catalog = CatalogResult()
    @Published var catalogLoading = false
    @Published var catalogLoaded = false

    // Local / downloads / stats
    @Published var localWorks: [LocalWork] = []
    @Published var localLoading = false
    @Published var stats = ListeningStats()
    @Published var statsLoading = false
    @Published var mediaCacheInfo = MediaCache.Info(dir: "", size: 0, limit: 0, files: 0)

    // Overlays
    @Published var toasts: [ToastEntry] = []
    @Published var loginOpen = false
    @Published var favoriteTarget: FavoriteTarget?
    @Published var playlistTarget: WorkSummary?
    @Published var playlistEditor: PlaylistEditorRequest?
    @Published var settingsOpen = false
    @Published var queueOpen = false
    @Published var sidebarVisible = true
    @Published var subtitleOpen = false
    @Published var backgroundCropOpen = false
    @Published var resourcePreview: MediaResource?
    @Published var confirmRequest: ConfirmRequest?
    @Published var dlsiteTarget: WorkSummary?
    @Published var dlsiteReviews: [DlsiteReview] = []
    @Published var dlsitePage = 0
    @Published var dlsiteHasMore = false
    @Published var dlsiteLoading = false
    @Published var dlsiteError: String?

    // Subtitles / sleep timer / background
    @Published var subtitle = SubtitleCueState()
    @Published var sleepDeadline: Date?
    @Published var sleepLabel = ""
    @Published var backgroundImage: NSImage?

    var detail: DetailPayload? { detailStack.last }

    var sleepTask: Task<Void, Never>?
    private var didLoadInitialTab = false

    init() {
        settings = Self.loadSettings()
        Theme.appearance = settings.appearance
        Theme.accentName = settings.theme
        player.settingsProvider = { [weak self] in self?.settings ?? AppSettings() }
        player.onPersist = { [weak self] saved in self?.store.savePlayer(saved) }
        player.onListening = { [weak self] delta, item in
            self?.store.addListening(seconds: delta, workId: item.workId, trackTitle: item.trackTitle)
        }
        player.onRecordHistory = { [weak self] item in self?.recordHistory(item) }
        player.onRecordPlay = { [weak self] item in self?.recordPlay(item) }
        player.onErrorToast = { [weak self] message in self?.toast(message, .error) }
        player.onTrackChanged = { [weak self] item in self?.handleTrackChanged(item) }

        downloads.settingsProvider = { [weak self] in self?.settings ?? AppSettings() }
        downloads.downloadDirProvider = { [weak self] in self?.settings.downloadDir ?? "" }
        downloads.http = http
        downloads.media = media
        downloads.onToast = { [weak self] message, kind in
            self?.toast(message, kind == "error" ? .error : kind == "success" ? .success : .info)
        }
        downloads.onLocalChanged = { [weak self] works in self?.localWorks = works }

        proxy.onResolved = { [weak self] resolution in
            guard let self else { return }
            self.proxyResolution = resolution
            self.applyNetwork()
        }

        media.downloadDirProvider = { [weak self] in self?.settings.downloadDir ?? "" }
        media.authTokenProvider = { [weak self] in self?.api.token }
        media.apiBaseUrlProvider = { [weak self] in self?.settings.apiBaseUrl ?? "" }
        media.backgroundImageProvider = { [weak self] in self?.resolvedBackgroundPath() ?? "" }
        media.builtinBackgroundsDir = Self.builtinBackgroundsDir
        media.cache.limitProvider = { [weak self] in
            Size.parse(self?.settings.cacheLimit) ?? 2 * 1024 * 1024 * 1024
        }
        refreshBackgroundImage()
    }

    static var builtinBackgroundsDir: URL? {
        Bundle.module.resourceURL?.appendingPathComponent("backgrounds", isDirectory: true)
    }

    // MARK: - i18n

    func t(_ text: String) -> String {
        I18n.shared.translate(text, language: settings.language)
    }

    // MARK: - Settings

    static func loadSettings() -> AppSettings {
        guard let data = try? Data(contentsOf: AppPaths.settings),
              let settings = try? JSONDecoder().decode(AppSettings.self, from: data)
        else { return AppSettings() }
        return settings
    }

    func saveSettings() {
        guard let data = try? JSONEncoder().encode(settings) else { return }
        try? data.write(to: AppPaths.settings, options: .atomic)
    }

    func updateSetting<T>(_ keyPath: WritableKeyPath<AppSettings, T>, _ value: T) {
        settings[keyPath: keyPath] = value
        saveSettings()
        applySettingSideEffects(keyPath)
    }

    /// Replaces the whole settings snapshot (used by dialog cancel).
    func applySettings(_ value: AppSettings) {
        settings = value
        Theme.appearance = value.appearance
        Theme.accentName = value.theme
        saveSettings()
        configureProxy()
        refreshBackgroundImage()
        Task {
            _ = await proxy.refresh(forceDetection: true)
            applyNetwork()
        }
    }

    func binding<T>(_ keyPath: WritableKeyPath<AppSettings, T>) -> Binding<T> {
        Binding(
            get: { self.settings[keyPath: keyPath] },
            set: { self.updateSetting(keyPath, $0) }
        )
    }

    private func applySettingSideEffects<T>(_ keyPath: WritableKeyPath<AppSettings, T>) {
        let any = keyPath as AnyKeyPath
        if any == \AppSettings.appearance {
            Theme.appearance = settings.appearance
        }
        if any == \AppSettings.theme {
            Theme.accentName = settings.theme
        }
        if any == \AppSettings.proxy || any == \AppSettings.proxyMode
            || any == \AppSettings.forceCustomProxy || any == \AppSettings.requestTimeout {
            reconfigureProxy()
        }
        if any == \AppSettings.apiMirror || any == \AppSettings.apiBaseUrl {
            Task { await resolveApiBase() }
        }
        if any == \AppSettings.backgroundType || any == \AppSettings.backgroundImage {
            refreshBackgroundImage()
        }
        if any == \AppSettings.downloadDir {
            localWorks = downloads.listLocal()
        }
        if any == \AppSettings.cacheLimit {
            media.cache.limitProvider = { [weak self] in
                Size.parse(self?.settings.cacheLimit) ?? 2 * 1024 * 1024 * 1024
            }
        }
    }

    // MARK: - Network

    func configureProxy() {
        proxy.mode = settings.proxyMode
        proxy.customProxy = settings.proxy
        proxy.forceCustomProxy = settings.forceCustomProxy
        proxy.apiBaseUrl = settings.apiBaseUrl
        proxy.requestTimeout = settings.requestTimeout / 1000
    }

    func reconfigureProxy() {
        configureProxy()
        Task {
            _ = await proxy.refresh(forceDetection: true)
            applyNetwork()
        }
    }

    func applyNetwork() {
        let effective = proxy.effectiveProxy
        let timeout = settings.requestTimeout / 1000
        api.configure(baseUrl: settings.apiBaseUrl, token: api.token, proxy: effective, timeout: timeout)
        media.configure(
            proxy: effective, timeout: timeout,
            cacheLimit: Size.parse(settings.cacheLimit) ?? 2 * 1024 * 1024 * 1024
        )
        downloads.http = http
    }

    /// Resolves the active API endpoint for the selected mirror.
    func resolveApiBase() async {
        switch settings.apiMirror {
        case .auto:
            mirrorProbing = true
            let probes = await proxy.probeApiMirrors(timeout: 5)
            apiMirrorProbes = probes
            mirrorProbing = false
            if let best = probes.first(where: { $0.ok }) {
                settings.apiBaseUrl = best.mirror.url
            }
        case .custom:
            break
        default:
            if let mirror = ApiMirror.builtIn.first(where: { $0.id == settings.apiMirror }) {
                settings.apiBaseUrl = mirror.url
            }
        }
        saveSettings()
        applyNetwork()
    }

    func probeMirrorsNow() async {
        mirrorProbing = true
        let probes = await proxy.probeApiMirrors(timeout: 5)
        apiMirrorProbes = probes
        mirrorProbing = false
        if settings.apiMirror == .auto, let best = probes.first(where: { $0.ok }) {
            settings.apiBaseUrl = best.mirror.url
            saveSettings()
            applyNetwork()
        }
    }

    func detectProxy() async {
        configureProxy()
        _ = await proxy.refresh(forceDetection: true, probeAll: true)
    }

    // MARK: - Bootstrap

    func bootstrap() async {
        booting = true
        bootError = nil
        configureProxy()
        _ = await proxy.refresh(forceDetection: true)
        await resolveApiBase()
        applyNetwork()
        do {
            try await media.start()
        } catch {
            toast("本地媒体代理启动失败：\(error.localizedDescription)", .error)
        }
        await initializeAuth()
        restorePlayer()
        await refreshFavorites()
        await loadPlaylists()
        historyEntries = store.history
        refreshBackgroundImage()
        booted = true
        booting = false
        if !didLoadInitialTab {
            didLoadInitialTab = true
            await loadList(tab, reset: true)
        }
        await runDemoHookIfNeeded()
    }

    /// Local verification hook. `ASMRER_DEMO` selects a screen or flow:
    /// settings, login, search, searchresults, stats, local, downloads,
    /// favorites, playlists, history, random, detail, play, queue, subtitle,
    /// favorite, addplaylist, playlisteditor, confirm, preview, crop, dlsite.
    private func runDemoHookIfNeeded() async {
        guard let demo = ProcessInfo.processInfo.environment["ASMRER_DEMO"], !demo.isEmpty else {
            return
        }
        func openFirstPlayable() async -> DetailPayload? {
            for work in (lists[tab]?.works ?? []).prefix(10) {
                await openDetail(work.id, push: false)
                if let payload = detail { return payload }
            }
            return nil
        }
        switch demo {
        case "boot":
            booted = false
        case "settings":
            settingsOpen = true
        case "login":
            loginOpen = true
        case "loginaccount":
            let env = ProcessInfo.processInfo.environment
            if let name = env["ASMRER_DEMO_USER"], let password = env["ASMRER_DEMO_PASSWORD"] {
                try? await login(name: name, password: password)
            }
        case "search":
            selectTab(.search)
        case "searchresults":
            selectTab(.search)
            searchDraft.keyword = ProcessInfo.processInfo.environment["ASMRER_DEMO_QUERY"] ?? "耳"
            await submitSearch()
        case "stats", "local", "downloads", "favorites", "playlists", "history", "random":
            let target = Tab(rawValue: demo) ?? .stats
            selectTab(target)
            if target == .random { await loadRandom() }
        case "detail":
            _ = await openFirstPlayable()
        case "play":
            if let payload = await openFirstPlayable() { playWork(payload) }
        case "queue":
            if let payload = await openFirstPlayable() { playWork(payload) }
            queueOpen = true
        case "subtitle":
            if let payload = await openFirstPlayable() { playWork(payload) }
            if let track = player.state.current?.subtitle { await loadSubtitle(track) }
            subtitleOpen = true
        case "favorite":
            if let payload = await openFirstPlayable() {
                openFavorite(payload.work.summary, review: payload.review)
            }
        case "favoriteview":
            if let payload = await openFirstPlayable() {
                favoriteTarget = FavoriteTarget(
                    workId: payload.work.id, title: payload.work.title,
                    coverUrl: payload.work.summary.coverUrl, review: payload.review
                )
            }
        case "addplaylist":
            if let payload = await openFirstPlayable() { playlistTarget = payload.work.summary }
        case "playlisteditor":
            playlistEditor = PlaylistEditorRequest(playlist: nil, workId: nil)
        case "confirm":
            askResetStats()
        case "preview":
            if let payload = await openFirstPlayable() {
                resourcePreview = payload.tracks.groups.flatMap(\.resources)
                    .first { $0.kind == .text || $0.kind == .image }
            }
        case "crop":
            if let path = ProcessInfo.processInfo.environment["ASMRER_DEMO_IMAGE"] {
                updateSetting(\.backgroundType, .image)
                updateSetting(\.backgroundImage, path)
                backgroundCropOpen = true
            }
        case "dlsite":
            updateSetting(\.dlsiteReviews, true)
            if let work = (lists[tab]?.works ?? []).first(where: { !$0.sourceId.isEmpty }) {
                dlsiteTarget = work
            }
        default:
            break
        }
    }

    func retryBootstrap() async {
        await bootstrap()
    }

    private func restorePlayer() {
        let saved = store.player
        guard !saved.queue.isEmpty else {
            player.setVolume(settings.defaultVolume)
            player.setSpeed(settings.defaultSpeed)
            return
        }
        let queue = saved.queue.map { Convert.rehydrateQueueItem($0, media: media) }
        player.restore(saved, queue: queue)
    }

    // MARK: - Background

    func resolvedBackgroundPath() -> String? {
        let value = settings.backgroundImage
        guard !value.isEmpty else { return nil }
        if value.hasPrefix("builtin:") {
            let name = (String(value.dropFirst("builtin:".count)) as NSString).lastPathComponent
            return Self.builtinBackgroundsDir?.appendingPathComponent(name).path
        }
        return value
    }

    func refreshBackgroundImage() {
        guard settings.backgroundType == .image, let path = resolvedBackgroundPath() else {
            backgroundImage = nil
            return
        }
        backgroundImage = NSImage(contentsOfFile: path)
    }

    func builtinBackgrounds() -> [String] {
        guard let dir = Self.builtinBackgroundsDir else { return [] }
        let files = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
        return files.filter {
            ["png", "jpg", "jpeg", "webp", "gif", "bmp", "avif"].contains(
                ($0 as NSString).pathExtension.lowercased()
            )
        }.sorted()
    }

    // MARK: - Toasts / dialogs

    func toast(_ message: String, _ kind: ToastKind = .info) {
        let entry = ToastEntry(message: message, kind: kind)
        toasts.append(entry)
        if toasts.count > 5 { toasts.removeFirst(toasts.count - 5) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 4.2) { [weak self] in
            self?.toasts.removeAll { $0.id == entry.id }
        }
    }

    func dismissToast(_ id: UUID) {
        toasts.removeAll { $0.id == id }
    }

    func askDeletePlaylist(_ playlist: PlaylistSummary) {
        confirmRequest = ConfirmRequest(
            title: t("删除列表"),
            message: t("确定删除「\(playlist.name)」吗？此操作会同步删除 asmr.one 服务器上的该列表，且无法恢复。"),
            confirmLabel: t("删除"),
            kind: .deletePlaylist(playlist)
        )
    }

    func askDeleteLocal(_ work: LocalWork) {
        confirmRequest = ConfirmRequest(
            title: t("删除本地作品"),
            message: t("确定删除「\(work.title)」的本地文件吗？将删除 \(work.trackCount) 个音轨（\(Size.format(work.bytes))），且无法恢复。"),
            confirmLabel: t("删除"),
            kind: .deleteLocal(work)
        )
    }

    func askResetStats() {
        confirmRequest = ConfirmRequest(
            title: t("重置统计"),
            message: t("确定清空所有收听统计吗？时长、播放次数和排行都会被删除，且无法恢复。"),
            confirmLabel: t("重置"),
            kind: .resetStats
        )
    }

    // MARK: - Lifecycle

    func flush() {
        store.flush()
        saveSettings()
    }
}
