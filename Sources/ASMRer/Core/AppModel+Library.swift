import Foundation

extension AppModel {
    // MARK: - Raw → UI mapping

    func mapRaw(_ list: RawWorkList, mode: WorksMode, pageSize: Int) -> WorkListResult {
        var works = (list.works ?? []).map { Convert.toWorkSummary($0, media: media) }
        if settings.hideNsfw {
            works = works.filter { !$0.nsfw }
        }
        if user.isGuest {
            // The guest account is shared: never show someone else's review state.
            for index in works.indices {
                works[index].userRating = nil
                works[index].reviewText = ""
                works[index].progress = nil
            }
        }
        let pagination = list.pagination
        return WorkListResult(
            works: works,
            page: pagination?.currentPage ?? 1,
            pageSize: pagination?.pageSize ?? pageSize,
            total: pagination?.totalCount ?? works.count,
            mode: mode
        )
    }

    func handle(_ error: Error) {
        toast(error.localizedDescription, .error)
        if case let HTTPError.status(code, _) = error, code == 401 {
            Task { await handleUnauthorized() }
        }
    }

    // MARK: - Lists

    func selectTab(_ tab: Tab) {
        self.tab = tab
        detailStack = []
        selectedPlaylist = nil
        queueOpen = false
        switch tab {
        case .search:
            if !catalogLoaded { Task { await loadCatalog() } }
        case .history:
            historyEntries = store.history
        case .local:
            Task { await loadLocal() }
        case .stats:
            Task { await loadStats() }
        case .favorites, .playlists, .recommend, .latest, .popular, .random:
            break
        case .downloads:
            break
        }
        if lists[tab] == nil || (!(lists[tab]?.loaded ?? false) && tab != .search) {
            Task { await loadList(tab, reset: true) }
        }
    }

    func loadList(_ tab: Tab, reset: Bool = false) async {
        guard tab != .playlists else {
            if selectedPlaylist != nil { await loadPlaylistWorks(reset: reset) }
            return
        }
        var state = reset ? ListState() : (lists[tab] ?? ListState())
        state.pageSize = settings.pageSize
        guard !state.loading else { return }
        if !reset, state.loaded, !state.hasMore { return }
        let page = state.page + 1
        state.loading = true
        state.error = nil
        lists[tab] = state
        do {
            let result: WorkListResult
            switch tab {
            case .recommend:
                result = try await loadWorks(mode: .recommend, page: page)
            case .latest:
                result = try await loadWorks(
                    mode: .latest, page: page, order: latestOrder, asc: latestAsc
                )
            case .popular:
                result = try await loadWorks(mode: .popular, page: page)
            case .search:
                let raw = try await api.search(searchCommitted, page: page, pageSize: settings.pageSize)
                result = mapRaw(raw, mode: .search, pageSize: settings.pageSize)
            case .favorites:
                result = try await loadFavorites(page: page)
            case .history:
                result = loadHistory(page: page)
            case .random:
                result = try await loadWorks(mode: .random, page: page)
            case .local, .downloads, .stats, .playlists:
                result = WorkListResult(works: [], page: 1, pageSize: settings.pageSize, total: 0, mode: .latest)
            }
            var next = lists[tab] ?? ListState()
            next.page = page
            next.pageSize = settings.pageSize
            next.total = result.total
            next.works = reset ? result.works : next.works + result.works
            if !reset && result.works.isEmpty { next.total = next.works.count }
            next.loaded = true
            next.loading = false
            next.error = nil
            lists[tab] = next
        } catch {
            var next = lists[tab] ?? ListState()
            next.loading = false
            next.error = error.localizedDescription
            next.loaded = true
            lists[tab] = next
            handle(error)
        }
    }

    private func loadWorks(
        mode: WorksMode, page: Int, order: SortOrder = .release, asc: Bool = false
    ) async throws -> WorkListResult {
        let subtitle = false
        let raw: RawWorkList
        switch mode {
        case .popular:
            raw = try await api.popular(page: page, subtitle: subtitle)
        case .recommend:
            let uuid = user.recommenderUuid
            raw = uuid.isEmpty
                ? try await api.popular(page: page, subtitle: subtitle)
                : try await api.recommend(page: page, subtitle: subtitle, recommenderUuid: uuid)
        case .random:
            raw = try await api.randomWorks(page: page, pageSize: settings.pageSize, subtitle: subtitle)
        default:
            raw = try await api.listWorks(
                page: page, pageSize: settings.pageSize, order: order, asc: asc, subtitle: subtitle
            )
        }
        return mapRaw(raw, mode: mode, pageSize: settings.pageSize)
    }

    private func loadFavorites(page: Int) async throws -> WorkListResult {
        if user.isGuest {
            return WorkListResult(works: [], page: page, pageSize: settings.pageSize, total: 0, mode: .favorites)
        }
        let raw = try await api.getReviews(
            page: page, pageSize: settings.pageSize, progress: favoriteFilter?.rawValue
        )
        return mapRaw(raw, mode: .favorites, pageSize: settings.pageSize)
    }

    private func loadHistory(page: Int) -> WorkListResult {
        let entries = historyEntries.isEmpty ? store.history : historyEntries
        var unique: [WorkSummary] = []
        var seen = Set<Int>()
        for entry in entries {
            var work = Convert.rehydrateWork(entry.work, media: media)
            guard !seen.contains(work.id) else { continue }
            seen.insert(work.id)
            if settings.hideNsfw && work.nsfw { continue }
            unique.append(work)
        }
        let start = (page - 1) * settings.pageSize
        let slice = start < unique.count
            ? Array(unique[start..<min(unique.count, start + settings.pageSize)]) : []
        return WorkListResult(
            works: slice, page: page, pageSize: settings.pageSize,
            total: unique.count, mode: .history
        )
    }

    func refreshCurrentList() async {
        switch tab {
        case .playlists:
            if selectedPlaylist != nil { await loadPlaylistWorks(reset: true) }
        case .history:
            historyEntries = store.history
            await loadList(.history, reset: true)
        case .local:
            await loadLocal()
        case .downloads:
            break
        case .stats:
            await loadStats()
        default:
            await loadList(tab, reset: true)
        }
    }

    func reloadLatest(order: SortOrder) async {
        latestOrder = order
        await loadList(.latest, reset: true)
    }

    // MARK: - Detail

    func openDetail(_ workId: Int, push: Bool = true) async {
        detailLoading = true
        detailError = nil
        do {
            let raw = try await api.getWork(workId: workId)
            let rawTracks = try await api.getTracks(workId: workId)
            let work = Convert.toWorkDetail(raw, media: media)
            let tracks = Convert.buildWorkTracks(
                work: work.summary, rawTracks: rawTracks, media: media,
                preferred: settings.preferredAudio, preferSoundEffect: settings.preferSoundEffect
            )
            var review = ReviewState(
                workId: workId, rating: nil, reviewText: "", progress: nil, hasReview: false
            )
            if !user.isGuest { review = Convert.toReviewState(work.summary) }
            let payload = DetailPayload(
                work: work, tracks: tracks,
                favorite: favoriteIds.contains(workId), review: review
            )
            if push {
                detailStack.append(payload)
            } else if detailStack.isEmpty {
                detailStack.append(payload)
            } else {
                detailStack[detailStack.count - 1] = payload
            }
            detailLoading = false
        } catch {
            detailLoading = false
            detailError = error.localizedDescription
            handle(error)
        }
    }

    func closeDetail() {
        if !detailStack.isEmpty { detailStack.removeLast() }
        detailError = nil
    }

    func clearDetail() {
        detailStack = []
        detailError = nil
    }

    /// Looks a work up in anything already loaded; used by history / stats.
    func findWork(_ id: Int) -> WorkSummary? {
        for state in lists.values {
            if let work = state.works.first(where: { $0.id == id }) { return work }
        }
        if let work = detailStack.reversed().first(where: { $0.work.id == id }) {
            return work.work.summary
        }
        if let entry = store.history.first(where: { $0.work.id == id }) { return entry.work }
        return nil
    }

    // MARK: - Search

    func loadCatalog() async {
        guard !catalogLoading else { return }
        catalogLoading = true
        async let tags = api.getTags()
        async let circles = api.getCircles()
        async let vas = api.getVas()
        let tagList = await tags
        let circleList = await circles
        let vaList = await vas
        catalog = CatalogResult(
            tags: tagList.map { BrowseEntry(id: String($0.id), name: $0.name, count: $0.count ?? 0) },
            circles: circleList.compactMap { circle in
                let name = circle.name ?? circle.i18n?["zh-cn"]?.name ?? ""
                guard !name.isEmpty else { return nil }
                return BrowseEntry(id: circle.id.map(String.init) ?? name, name: name, count: circle.count ?? 0)
            }.sorted { $0.count > $1.count },
            vas: vaList.compactMap { va in
                let name = va.name ?? va.i18n?["zh-cn"]?.name ?? ""
                guard !name.isEmpty else { return nil }
                return BrowseEntry(id: va.id?.value ?? name, name: name, count: va.count ?? 0)
            }.sorted { $0.count > $1.count }
        )
        catalogLoading = false
        catalogLoaded = true
    }

    func submitSearch() async {
        searchCommitted = searchDraft
        tab = .search
        detailStack = []
        await loadList(.search, reset: true)
    }

    func resetSearch() async {
        searchDraft = SearchParams()
        searchCommitted = SearchParams()
        lists[.search] = ListState()
    }

    // MARK: - Random

    func loadRandom() async {
        randomLoading = true
        randomError = nil
        do {
            let page = Int.random(in: 1...80)
            let raw = try await api.randomWorks(page: page, pageSize: 1, subtitle: false)
            var works = (raw.works ?? []).map { Convert.toWorkSummary($0, media: media) }
            if settings.hideNsfw { works = works.filter { !$0.nsfw } }
            if let first = works.first {
                randomWork = first
            } else {
                randomError = t("暂时没有可推荐的作品。")
            }
        } catch {
            randomError = error.localizedDescription
        }
        randomLoading = false
    }

    // MARK: - Local / stats

    func loadLocal() async {
        localLoading = true
        localWorks = downloads.listLocal()
        localLoading = false
    }

    func loadStats() async {
        statsLoading = true
        stats = store.listeningStats(favoriteCount: favoriteCount)
        statsLoading = false
    }

    func resetStats() {
        store.resetStats()
        stats = store.listeningStats(favoriteCount: favoriteCount)
        toast(t("已重置统计。"), .success)
    }

    // MARK: - History

    func recordHistory(_ item: QueueItem) {
        if let work = findWork(item.workId) {
            store.addHistory(work, trackTitle: item.trackTitle)
        } else {
            store.addHistory(Self.fallbackWork(item), trackTitle: item.trackTitle)
        }
        historyEntries = store.history
    }

    func recordPlay(_ item: QueueItem) {
        let work = findWork(item.workId) ?? Self.fallbackWork(item)
        store.recordPlay(work: work, trackTitle: item.trackTitle)
    }

    static func fallbackWork(_ item: QueueItem) -> WorkSummary {
        WorkSummary(
            id: item.workId, title: item.workTitle, circleName: "", circleId: nil,
            coverUrl: item.coverUrl, mainCoverUrl: item.coverUrl,
            coverRemoteUrl: item.coverRemoteUrl, mainCoverRemoteUrl: item.coverRemoteUrl,
            tags: [], vas: [], nsfw: false, rating: 0, reviewCount: 0, dlCount: 0,
            price: 0, release: "", createDate: "", duration: 0, hasSubtitle: false,
            sourceId: item.sourceId, sourceUrl: "", ageCategory: "",
            progress: nil, userRating: nil, reviewText: nil
        )
    }

    func clearHistory() async {
        store.clearHistory()
        historyEntries = []
        await loadList(.history, reset: true)
        toast(t("已清空播放历史。"), .success)
    }
}
