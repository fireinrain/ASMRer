import Foundation

extension AppModel {
    // MARK: - Playing works

    /// Starts playing a work. The whole selected media group is queued, so
    /// works split over several folders (discs, bonus tracks, SE folders…)
    /// are not truncated to the first folder. `folderKey`, when given, picks
    /// the media group instead.
    func playWork(_ payload: DetailPayload, folderKey: String? = nil, startIndex: Int = 0) {
        let groupKey = folderKey.flatMap { key in
            payload.tracks.groups.contains { $0.key == key } ? key : nil
        } ?? payload.tracks.selectedGroup
        playGroup(payload, groupKey: groupKey, startIndex: startIndex)
    }

    /// Plays a work from a list row, fetching its detail when not cached yet.
    func playWorkById(_ workId: Int, folderKey: String? = nil, startIndex: Int = 0) async {
        if let payload = detailStack.last(where: { $0.work.id == workId }) {
            playWork(payload, folderKey: folderKey, startIndex: startIndex)
            return
        }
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
            playWork(payload, folderKey: folderKey, startIndex: startIndex)
        } catch {
            handle(error)
        }
    }

    func queueItems(from group: MediaResourceGroup, work: WorkSummary) -> [QueueItem] {
        group.resources
            .filter { $0.kind == .audio || $0.kind == .video }
            .map { resource in
                QueueItem(
                    key: "\(resource.key)@\(work.id)",
                    workId: work.id,
                    workTitle: work.title,
                    trackTitle: resource.title,
                    url: resource.url,
                    remoteUrl: resource.remoteUrl,
                    duration: resource.duration,
                    coverUrl: work.coverUrl,
                    coverRemoteUrl: work.coverRemoteUrl ?? "",
                    folder: resource.folder,
                    sourceId: work.sourceId,
                    mediaKind: resource.kind == .video ? "video" : "audio",
                    subtitle: resource.subtitle.map {
                        SubtitleTrack(url: $0.url, remoteUrl: $0.remoteUrl, format: $0.format, title: $0.title)
                    }
                )
            }
    }

    func playGroup(_ payload: DetailPayload, groupKey: String, startIndex: Int = 0) {
        let group = payload.tracks.groups.first { $0.key == groupKey && $0.kind == .media }
            ?? payload.tracks.groups.first { $0.kind == .media }
        guard let group else {
            toast(t("这个分组没有可播放的媒体。"), .error)
            return
        }
        let items = queueItems(from: group, work: payload.work.summary)
        guard !items.isEmpty else {
            toast(t("这个分组没有可播放的媒体。"), .error)
            return
        }
        player.play(items: items, startIndex: max(0, startIndex))
    }

    func enqueueWork(_ payload: DetailPayload) {
        let group = payload.tracks.groups.first { $0.key == payload.tracks.selectedGroup }
            ?? payload.tracks.groups.first { $0.kind == .media }
        guard let group else { return }
        let items = queueItems(from: group, work: payload.work.summary)
        guard !items.isEmpty else { return }
        player.enqueue(items)
        toast(t("已加入播放队列。"), .success)
    }

    func enqueueGroup(_ payload: DetailPayload, groupKey: String) {
        let group = payload.tracks.groups.first { $0.key == groupKey }
            ?? payload.tracks.groups.first { $0.kind == .media }
        guard let group else { return }
        let items = queueItems(from: group, work: payload.work.summary)
        guard !items.isEmpty else { return }
        player.enqueue(items)
        toast(t("已加入播放队列。"), .success)
    }

    func playLocal(_ work: LocalWork) {
        let items = downloads.playLocal(workId: work.workId)
        guard !items.isEmpty else {
            toast(t("本地作品不存在或已被删除。"), .error)
            return
        }
        player.play(items: items, startIndex: 0)
    }

    func openResource(_ resource: MediaResource, payload: DetailPayload) {
        switch resource.kind {
        case .audio, .video:
            let group = payload.tracks.groups.first { group in
                group.resources.contains { $0.key == resource.key }
            }
            let key = group?.key ?? payload.tracks.selectedGroup
            let index = group?.resources.filter { $0.kind == .audio || $0.kind == .video }
                .firstIndex { $0.key == resource.key } ?? 0
            playGroup(payload, groupKey: key, startIndex: index)
        default:
            resourcePreview = resource
        }
    }

    // MARK: - Player controls

    func seekBy(_ seconds: Double) {
        player.seekBy(seconds)
    }

    func setVolume(_ value: Double) {
        player.setVolume(value)
        updateSetting(\.defaultVolume, value)
    }

    func setSpeed(_ value: Double) {
        player.setSpeed(value)
        updateSetting(\.defaultSpeed, value)
    }

    func cycleSpeed() {
        let values: [Double] = [0.5, 0.75, 1, 1.25, 1.5, 1.75, 2]
        let current = player.state.speed
        let next = values.first { $0 > current + 0.001 } ?? values[0]
        setSpeed(next)
    }

    func toggleMute() {
        if player.state.volume > 0 {
            setVolume(0)
        } else {
            setVolume(80)
        }
    }

    func playNext() { player.next() }
    func playPrevious() { player.previous() }
    func togglePlay() { player.toggle() }

    // MARK: - Subtitles

    func handleTrackChanged(_ item: QueueItem?) {
        subtitle = SubtitleCueState()
        guard let item else { return }
        if let track = item.subtitle, settings.subtitles || settings.subtitleStatusBar {
            if settings.subtitles { subtitleOpen = true }
            Task { await loadSubtitle(track) }
        } else {
            subtitleOpen = false
        }
    }

    func loadSubtitle(_ track: SubtitleTrack, force: Bool = false) async {
        let key = track.remoteUrl
        if !force, subtitle.loadedFor == key, !subtitle.cues.isEmpty { return }
        subtitle.loading = true
        subtitle.error = nil
        subtitle.sourceTitle = track.title
        subtitle.cues = []
        subtitle.loadedFor = key
        defer { subtitle.loading = false }
        var urlString = track.url
        if force {
            urlString += (urlString.contains("?") ? "&" : "?") + "_refresh=\(Int(Date().timeIntervalSince1970))"
        }
        guard let url = URL(string: urlString) else {
            subtitle.error = "字幕地址无效。"
            return
        }
        do {
            let (data, _) = try await URLSession.shared.data(from: url)
            let text = TextEncoding.decode(data)
            subtitle.cues = SubtitleParser.parse(text, format: track.format)
        } catch {
            subtitle.error = error.localizedDescription
        }
    }

    func refreshSubtitle() async {
        guard let track = player.state.current?.subtitle else { return }
        await loadSubtitle(track, force: true)
    }

    func toggleSubtitlePanel() {
        guard player.state.current?.subtitle != nil else {
            toast(t("当前音轨没有字幕"), .info)
            return
        }
        subtitleOpen.toggle()
    }

    func seekToCue(_ cue: SubtitleCue) {
        player.seek(cue.start)
    }

    /// Cue shown in the subtitle panel, based on the live playback position.
    func activeCueIndex() -> Int? {
        SubtitleParser.index(at: player.state.position, in: subtitle.cues)
    }

    func waitingCueIndex() -> Int? {
        SubtitleParser.waiting(at: player.state.position, in: subtitle.cues)
    }

    // MARK: - Sleep timer

    func setSleepTimer(seconds: Double, label: String) {
        sleepTask?.cancel()
        sleepDeadline = Date().addingTimeInterval(seconds)
        sleepLabel = label
        sleepTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard let self else { return }
                self.player.pause()
                self.sleepDeadline = nil
                self.sleepLabel = ""
                self.toast(self.t("定时停止：已暂停播放。"), .info)
            }
        }
    }

    func cancelSleepTimer() {
        sleepTask?.cancel()
        sleepTask = nil
        sleepDeadline = nil
        sleepLabel = ""
    }
}
