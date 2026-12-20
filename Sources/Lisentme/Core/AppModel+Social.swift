import Foundation

extension AppModel {
    // MARK: - Favorites (asmr.one reviews)

    func refreshFavorites() async {
        if user.isGuest {
            favoriteIds = []
            favoriteCount = 0
            return
        }
        let ids = await api.getAllReviewIds()
        favoriteIds = Set(ids)
        favoriteCount = ids.count
    }

    func isFavorite(_ workId: Int) -> Bool { favoriteIds.contains(workId) }

    func openFavorite(_ work: WorkSummary, review: ReviewState? = nil) {
        guard requireAccount() else { return }
        let state = review ?? Convert.toReviewState(work)
        favoriteTarget = FavoriteTarget(
            workId: work.id, title: work.title, coverUrl: work.coverUrl, review: state
        )
    }

    func openFavoriteForCurrent() {
        guard let item = player.state.current else { return }
        let work = findWork(item.workId) ?? Self.fallbackWork(item)
        openFavorite(work)
    }

    func saveFavorite(
        target: FavoriteTarget, rating: Int?, reviewText: String, progress: ReviewProgress?
    ) async throws -> ReviewState {
        guard requireAccount() else {
            throw HTTPError.server(t("请先登录 asmr.one 账号后再使用收藏 / 列表功能。"))
        }
        let text = String(reviewText.prefix(4000))
        let hasReview = rating != nil || !text.trimmingCharacters(in: .whitespaces).isEmpty || progress != nil
        if hasReview {
            try await api.saveReview(
                workId: target.workId, rating: .some(rating), reviewText: text,
                progress: .some(progress)
            )
            favoriteIds.insert(target.workId)
        } else {
            try await api.deleteReview(workId: target.workId)
            favoriteIds.remove(target.workId)
        }
        favoriteCount = favoriteIds.count
        let state = ReviewState(
            workId: target.workId, rating: rating, reviewText: text,
            progress: progress, hasReview: hasReview
        )
        updateDetailReview(workId: target.workId, favorite: hasReview, review: state)
        toast(hasReview ? t("已保存收藏。") : t("已取消收藏。"), .success)
        await refreshCurrentList()
        return state
    }

    func removeFavorite(workId: Int) async throws {
        guard requireAccount() else { return }
        try await api.deleteReview(workId: workId)
        favoriteIds.remove(workId)
        favoriteCount = favoriteIds.count
        let state = ReviewState(
            workId: workId, rating: nil, reviewText: "", progress: nil, hasReview: false
        )
        updateDetailReview(workId: workId, favorite: false, review: state)
        toast(t("已取消收藏。"), .success)
        await refreshCurrentList()
    }

    func updateDetailReview(workId: Int, favorite: Bool, review: ReviewState) {
        for index in detailStack.indices where detailStack[index].work.id == workId {
            detailStack[index].favorite = favorite
            detailStack[index].review = review
            detailStack[index].work.summary.userRating = review.rating
            detailStack[index].work.summary.reviewText = review.reviewText
            detailStack[index].work.summary.progress = review.progress
        }
    }

    func setFavoriteFilter(_ filter: ReviewProgress?) async {
        favoriteFilter = filter
        if tab == .favorites { await loadList(.favorites, reset: true) }
    }

    // MARK: - Playlists

    static func toPlaylistSummary(_ raw: RawPlaylist) -> PlaylistSummary {
        let name = raw.name.isEmpty ? "未命名列表" : raw.name
        return PlaylistSummary(
            id: raw.id, name: name, description: raw.description ?? "",
            count: raw.worksCount ?? 0, privacy: raw.privacy ?? 0,
            latestWorkId: raw.latestWorkID,
            system: name.hasPrefix("__SYS_PLAYLIST_")
        )
    }

    func loadPlaylists() async {
        guard !user.isGuest else {
            playlists = []
            return
        }
        guard let raw = try? await api.getPlaylists(page: 1, pageSize: 100, filterBy: "all") else {
            return
        }
        playlists = (raw.playlists ?? []).map(Self.toPlaylistSummary).filter { !$0.system }
    }

    func selectPlaylist(_ playlist: PlaylistSummary?) {
        selectedPlaylist = playlist
        playlistWorks = ListState()
        if playlist != nil {
            Task { await loadPlaylistWorks(reset: true) }
        }
    }

    func loadPlaylistWorks(reset: Bool = false) async {
        guard let playlist = selectedPlaylist else { return }
        var state = reset ? ListState() : playlistWorks
        guard !state.loading else { return }
        if !reset, state.loaded, !state.hasMore { return }
        let page = state.page + 1
        state.loading = true
        state.error = nil
        playlistWorks = state
        do {
            let raw: RawWorkList
            if user.isGuest {
                raw = RawWorkList(works: [], pagination: nil)
            } else {
                raw = try await api.getPlaylistWorks(playlistId: playlist.id, page: page, pageSize: 30)
            }
            let result = mapRaw(raw, mode: .playlist, pageSize: 30)
            var next = playlistWorks
            next.page = page
            next.pageSize = 30
            next.total = result.total
            next.works = reset ? result.works : next.works + result.works
            next.loaded = true
            next.loading = false
            playlistWorks = next
        } catch {
            var next = playlistWorks
            next.loading = false
            next.error = error.localizedDescription
            next.loaded = true
            playlistWorks = next
            handle(error)
        }
    }

    func createPlaylist(
        name: String, description: String, privacy: Int, workId: Int?
    ) async throws {
        guard requireAccount() else { return }
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { throw HTTPError.server(t("请输入列表名称。")) }
        let id = try await api.createPlaylist(
            name: trimmed, description: description, privacy: privacy
        )
        if let workId, workId > 0 {
            try await api.addWorksToPlaylist(playlistId: id, workIds: [workId])
        }
        await loadPlaylists()
        toast(t("已创建列表「\(trimmed)」。"), .success)
    }

    func editPlaylist(_ playlist: PlaylistSummary, name: String, description: String, privacy: Int) async throws {
        guard requireAccount() else { return }
        try await api.editPlaylist(
            playlistId: playlist.id, name: name, description: description, privacy: privacy
        )
        await loadPlaylists()
        if selectedPlaylist?.id == playlist.id {
            selectedPlaylist = playlists.first { $0.id == playlist.id }
        }
        toast(t("列表信息已更新。"), .success)
    }

    func deletePlaylist(_ playlist: PlaylistSummary) async {
        guard requireAccount() else { return }
        do {
            try await api.deletePlaylist(playlistId: playlist.id)
            await loadPlaylists()
            if selectedPlaylist?.id == playlist.id { selectedPlaylist = nil }
            toast(t("列表已删除。"), .success)
        } catch {
            toast(error.localizedDescription, .error)
        }
    }

    func addToPlaylist(_ playlist: PlaylistSummary, workId: Int) async {
        guard requireAccount() else { return }
        do {
            try await api.addWorksToPlaylist(playlistId: playlist.id, workIds: [workId])
            await loadPlaylists()
            toast(t("已添加到列表。"), .success)
            playlistTarget = nil
        } catch {
            toast(error.localizedDescription, .error)
        }
    }

    func removeFromPlaylist(_ playlist: PlaylistSummary, workId: Int) async {
        guard requireAccount() else { return }
        do {
            try await api.removeWorksFromPlaylist(playlistId: playlist.id, workIds: [workId])
            await loadPlaylistWorks(reset: true)
            toast(t("已从列表移除。"), .success)
        } catch {
            toast(error.localizedDescription, .error)
        }
    }

}
