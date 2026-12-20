import Foundation

/// Port of the original `src/convert.ts`: API payloads to UI models.
enum Convert {
    private static let qualityFolder = try! NSRegularExpression(
        pattern: "(mp3|wav|flac|ogg|m4a|opus|aac|wma|高音质|无损|hi-?res)", options: .caseInsensitive
    )
    private static let subtitleFile = try! NSRegularExpression(
        pattern: "\\.(vtt|srt|lrc|ass|ssa|sub)$", options: .caseInsensitive
    )
    private static let audioTypeOrder = PreferredAudio.priority

    // MARK: - Works

    static func toWorkSummary(_ raw: RawWork, media: MediaServer) -> WorkSummary {
        let cover = raw.thumbnailCoverUrl ?? raw.samCoverUrl ?? raw.mainCoverUrl ?? ""
        let main = raw.mainCoverUrl ?? raw.samCoverUrl ?? cover
        return WorkSummary(
            id: raw.id,
            title: raw.title ?? raw.name ?? "作品 #\(raw.id)",
            circleName: raw.circle?.name ?? raw.name ?? "",
            circleId: raw.circle?.id ?? raw.circleId,
            coverUrl: media.imageUrl(cover),
            mainCoverUrl: media.imageUrl(main),
            coverRemoteUrl: cover.isEmpty ? nil : cover,
            mainCoverRemoteUrl: main.isEmpty ? nil : main,
            tags: (raw.tags ?? []).compactMap(\.name).filter { !$0.isEmpty },
            vas: (raw.vas ?? []).compactMap(\.name).filter { !$0.isEmpty },
            nsfw: raw.nsfw ?? false,
            rating: raw.rateAverage ?? 0,
            reviewCount: raw.reviewCount ?? 0,
            dlCount: raw.dlCount ?? 0,
            price: raw.price ?? 0,
            release: raw.release ?? "",
            createDate: raw.createDate ?? "",
            duration: raw.duration ?? 0,
            hasSubtitle: raw.hasSubtitle ?? false,
            sourceId: raw.sourceId ?? "",
            sourceUrl: (raw.sourceUrl?.isEmpty == false) ? raw.sourceUrl! : "https://asmr.one/work/\(raw.id)",
            ageCategory: raw.ageCategoryString ?? "",
            progress: ReviewProgress(rawValue: raw.progress ?? ""),
            userRating: normalizeRating(raw.userRating),
            reviewText: raw.reviewText ?? ""
        )
    }

    static func normalizeRating(_ value: Double?) -> Int? {
        guard let value, value.isFinite, value > 0 else { return nil }
        return min(5, Int(value.rounded()))
    }

    static func toReviewState(_ work: WorkSummary) -> ReviewState {
        let rating = normalizeRating(work.userRating.map(Double.init))
        let text = work.reviewText ?? ""
        let progress = work.progress
        return ReviewState(
            workId: work.id,
            rating: rating,
            reviewText: text,
            progress: progress,
            hasReview: rating != nil || !text.trimmingCharacters(in: .whitespaces).isEmpty || progress != nil
        )
    }

    static func toWorkDetail(_ raw: RawWork, media: MediaServer) -> WorkDetail {
        let summary = toWorkSummary(raw, media: media)
        let tags = (raw.tags ?? []).compactMap { tag -> TagInfo? in
            let name = tag.name ?? tag.i18n?["zh-cn"]?.name ?? tag.i18n?["ja-jp"]?.name ?? ""
            return name.isEmpty ? nil : TagInfo(id: tag.id, name: name, count: tag.count)
        }
        let vas = (raw.vas ?? []).enumerated().map { index, va in
            TagInfo(id: index, name: va.name ?? "", count: va.count)
        }
        return WorkDetail(summary: summary, tagDetails: tags, vaDetails: vas)
    }

    // MARK: - Tracks

    private struct FlatTrack {
        var track: RawTrack
        var path: [String]
        var folder: String
        var order: Int
    }

    private static func flatten(_ nodes: [RawTrack], path: [String], out: inout [FlatTrack], order: inout Int) {
        for node in nodes {
            if node.type == "folder" || node.children != nil {
                let title = (node.title ?? "").trimmingCharacters(in: .whitespaces)
                flatten(node.children ?? [], path: title.isEmpty ? path : path + [title], out: &out, order: &order)
                continue
            }
            let stream = node.mediaStreamUrl ?? node.mediaDownloadUrl ?? ""
            guard !stream.isEmpty else { continue }
            out.append(FlatTrack(
                track: node, path: path,
                folder: path.last ?? "默认", order: order
            ))
            order += 1
        }
    }

    private static func stripExtension(_ value: String) -> String {
        value.replacingOccurrences(
            of: "\\.[a-z0-9]{2,5}$", with: "", options: [.regularExpression, .caseInsensitive]
        ).trimmingCharacters(in: .whitespaces).lowercased()
    }

    private static func extFromName(_ name: String) -> String {
        guard let match = name.range(of: "\\.([a-z0-9]{2,5})$", options: [.regularExpression, .caseInsensitive])
        else { return "" }
        return String(name[match]).dropFirst().lowercased()
    }

    private static func extFromUrl(_ url: String) -> String {
        guard let path = URL(string: url)?.path else { return "" }
        return extFromName(path)
    }

    private static func toResourceKind(_ type: String) -> MediaResourceKind {
        MediaResourceKind(rawValue: type) ?? .other
    }

    /// Finds the subtitle that belongs to an audio node (same folder first).
    private static func findSubtitle(_ items: [FlatTrack], audio: FlatTrack) -> SubtitleTrack? {
        let audioTitle = (audio.track.title ?? "").trimmingCharacters(in: .whitespaces)
        guard !audioTitle.isEmpty else { return nil }
        let wanted = [audioTitle.lowercased(), stripExtension(audioTitle)]
        var fallback: SubtitleTrack?
        for item in items where item.track.type == "text" {
            let title = (item.track.title ?? "").trimmingCharacters(in: .whitespaces)
            let range = NSRange(title.startIndex..., in: title)
            guard let match = subtitleFile.firstMatch(in: title, range: range),
                  let matchRange = Range(match.range, in: title) else { continue }
            let base = String(title[..<matchRange.lowerBound]).trimmingCharacters(in: .whitespaces).lowercased()
            guard wanted.contains(base) else { continue }
            let stream = item.track.mediaStreamUrl ?? item.track.mediaDownloadUrl ?? ""
            guard !stream.isEmpty else { continue }
            let format = String(title[matchRange]).dropFirst().lowercased()
            let candidate = SubtitleTrack(
                url: stream, remoteUrl: stream, format: format, title: title
            )
            if item.folder == audio.folder { return candidate }
            if fallback == nil { fallback = candidate }
        }
        return fallback
    }

    private static func sortFlat(_ tracks: [FlatTrack]) -> [FlatTrack] {
        tracks.sorted { lhs, rhs in
            let byTitle = (lhs.track.title ?? "").localizedStandardCompare(rhs.track.title ?? "")
            if byTitle != .orderedSame { return byTitle == .orderedAscending }
            return lhs.order < rhs.order
        }
    }

    private static func folderHasSoundEffect(_ key: String, _ items: [FlatTrack]) -> Bool {
        let text = (key + " " + items.map { $0.track.title ?? "" }.joined(separator: " ")).lowercased()
        if text.range(of: "无\\s*se|無\\s*se|no\\s*se|なし|無し|without", options: .regularExpression) != nil {
            return false
        }
        return text.range(of: "(^|[^a-z])se([^a-z]|$)|効果音|effect|sfx", options: .regularExpression) != nil
    }

    private static func folderAudioType(_ items: [FlatTrack]) -> PreferredAudio? {
        for item in items where item.track.type == "audio" {
            let title = (item.track.title ?? "").lowercased()
            let stream = (item.track.mediaStreamUrl ?? item.track.mediaDownloadUrl ?? "").lowercased()
            for type in audioTypeOrder {
                if title.hasSuffix(".\(type.rawValue)") || stream.contains(".\(type.rawValue)") {
                    return type
                }
            }
        }
        let key = (items.first?.folder ?? "").lowercased()
        return audioTypeOrder.first { key.contains($0.rawValue) }
    }

    static func buildWorkTracks(
        work: WorkSummary,
        rawTracks: [RawTrack],
        media: MediaServer,
        preferred: PreferredAudio,
        preferSoundEffect: Bool = false
    ) -> WorkTracks {
        var flat: [FlatTrack] = []
        var order = 0
        flatten(rawTracks, path: [], out: &flat, order: &order)

        var topLevel: [String: [FlatTrack]] = [:]
        for item in flat {
            let key = item.path.count > 1 ? item.path[0] : item.folder
            topLevel[key, default: []].append(item)
        }

        let variantKeys = topLevel.keys.filter { key in
            let range = NSRange(key.startIndex..., in: key)
            return qualityFolder.firstMatch(in: key, range: range) != nil
        }
        let preferredOrder: [PreferredAudio] = preferred == .auto
            ? audioTypeOrder
            : [preferred] + audioTypeOrder.filter { $0 != preferred }
        func folderRank(_ key: String) -> Int {
            let items = topLevel[key] ?? []
            let seRank = (preferSoundEffect && folderHasSoundEffect(key, items)) ? 0 : 1
            let type = folderAudioType(items)
            let typeIndex = type.map { preferredOrder.firstIndex(of: $0) ?? -1 } ?? -1
            return seRank * 10 + (typeIndex < 0 ? audioTypeOrder.count : typeIndex)
        }
        let sortedVariants = variantKeys.sorted { folderRank($0) < folderRank($1) }

        func makeTracks(_ items: [FlatTrack], folderKey: String) -> [AudioTrack] {
            sortFlat(items.filter { $0.track.type == "audio" }).map { item in
                let stream = item.track.mediaStreamUrl ?? item.track.mediaDownloadUrl ?? ""
                let hash = (item.track.hash ?? "").split(separator: "/").last.map(String.init) ?? ""
                let subtitle = findSubtitle(items, audio: item)
                return AudioTrack(
                    key: "\(work.id):\(hash.isEmpty ? stream : hash)",
                    title: item.track.title ?? "未命名音轨",
                    duration: item.track.duration ?? 0,
                    size: item.track.size ?? 0,
                    url: media.streamUrl(stream),
                    remoteUrl: stream,
                    workId: work.id,
                    workTitle: work.title,
                    coverUrl: work.coverUrl,
                    coverRemoteUrl: work.coverRemoteUrl ?? "",
                    folder: folderKey,
                    subtitle: subtitle.map {
                        SubtitleTrack(
                            url: media.streamUrl($0.remoteUrl), remoteUrl: $0.remoteUrl,
                            format: $0.format, title: $0.title
                        )
                    }
                )
            }
        }

        var folders: [AudioFolder] = []
        if !sortedVariants.isEmpty {
            for key in sortedVariants {
                let tracks = makeTracks(topLevel[key] ?? [], folderKey: key)
                if !tracks.isEmpty { folders.append(AudioFolder(key: key, title: key, tracks: tracks)) }
            }
            let other = flat.filter { item in
                let key = item.path.count > 1 ? item.path[0] : item.folder
                return !sortedVariants.contains(key)
            }
            if !other.isEmpty {
                let tracks = makeTracks(other, folderKey: "other")
                if !tracks.isEmpty {
                    folders.append(AudioFolder(key: "other", title: "其它音轨", tracks: tracks))
                }
            }
        } else {
            let tracks = makeTracks(flat, folderKey: "all")
            if !tracks.isEmpty {
                folders.append(AudioFolder(key: "all", title: "全部音轨", tracks: tracks))
            }
        }

        // Every returned file, not just audio: used by the detail tabs.
        var resources: [MediaResource] = []
        for (index, item) in flat.enumerated() {
            let stream = item.track.mediaStreamUrl ?? item.track.mediaDownloadUrl ?? ""
            guard !stream.isEmpty else { continue }
            let title = item.track.title ?? "未命名"
            let kind = toResourceKind(item.track.type)
            let format = extFromName(title).isEmpty ? extFromUrl(stream) : extFromName(title)
            let matched = kind == .audio ? findSubtitle(flat, audio: item) : nil
            resources.append(MediaResource(
                key: "\(work.id):\(item.track.hash ?? (stream.isEmpty ? String(index) : stream))",
                kind: kind,
                title: title,
                format: format,
                size: item.track.size ?? 0,
                duration: item.track.duration ?? 0,
                url: media.streamUrl(stream),
                remoteUrl: stream,
                folder: item.folder,
                workId: work.id,
                workTitle: work.title,
                subtitle: matched
            ))
        }

        var groups: [MediaResourceGroup] = []
        var groupIndex: [String: Int] = [:]
        for resource in resources {
            let key: String
            let title: String
            let kind: MediaGroupKind
            switch resource.kind {
            case .audio, .video:
                key = resource.format.isEmpty ? resource.kind.rawValue : resource.format
                title = key.uppercased()
                kind = .media
            case .text:
                key = "subtitle"; title = "字幕"; kind = .subtitle
            case .image:
                key = "image"; title = "图片"; kind = .image
            default:
                key = "other"; title = "其他"; kind = .other
            }
            if let index = groupIndex[key] {
                groups[index].resources.append(resource)
            } else {
                groupIndex[key] = groups.count
                groups.append(MediaResourceGroup(key: key, title: title, kind: kind, resources: [resource]))
            }
        }

        func mediaRank(_ key: String) -> Int {
            PreferredAudio(rawValue: key).flatMap { preferredOrder.firstIndex(of: $0) } ?? audioTypeOrder.count
        }
        groups.sort { lhs, rhs in
            func rank(_ group: MediaResourceGroup) -> Int {
                switch group.kind {
                case .media: mediaRank(group.key)
                case .subtitle: 100
                case .image: 101
                case .other: 102
                }
            }
            return rank(lhs) < rank(rhs)
        }

        // Within one format, collapse same-named files: keep the longest duration.
        for index in groups.indices where groups[index].kind == .media {
            var indexByTitle: [String: Int] = [:]
            var deduped: [MediaResource] = []
            for resource in groups[index].resources {
                if let existing = indexByTitle[resource.title] {
                    if resource.duration > deduped[existing].duration { deduped[existing] = resource }
                } else {
                    indexByTitle[resource.title] = deduped.count
                    deduped.append(resource)
                }
            }
            groups[index].resources = deduped
        }

        let selectedGroup =
            groups.first { $0.kind == .media && $0.key == preferred.rawValue }?.key
            ?? groups.first { $0.kind == .media }?.key
            ?? groups.first?.key ?? ""

        return WorkTracks(
            workId: work.id,
            workTitle: work.title,
            folders: folders,
            selectedFolder: folders.first?.key ?? "",
            groups: groups,
            selectedGroup: selectedGroup,
            resources: resources
        )
    }

    static func folderToQueue(_ folder: AudioFolder, work: WorkSummary) -> [QueueItem] {
        folder.tracks.map { track in
            QueueItem(
                key: "\(track.key)@\(work.id)",
                workId: work.id,
                workTitle: work.title,
                trackTitle: track.title,
                url: track.url,
                remoteUrl: track.remoteUrl,
                duration: track.duration,
                coverUrl: work.coverUrl,
                coverRemoteUrl: work.coverRemoteUrl ?? "",
                folder: folder.key,
                sourceId: work.sourceId,
                mediaKind: "audio",
                subtitle: track.subtitle
            )
        }
    }

    static func findFolder(_ tracks: WorkTracks, key: String? = nil) -> AudioFolder? {
        if let key, let found = tracks.folders.first(where: { $0.key == key }) { return found }
        return tracks.folders.first { $0.key == tracks.selectedFolder } ?? tracks.folders.first
    }

    static func rehydrateWork(_ work: WorkSummary, media: MediaServer) -> WorkSummary {
        var copy = work
        if let remote = work.coverRemoteUrl { copy.coverUrl = media.imageUrl(remote) }
        if let remote = work.mainCoverRemoteUrl { copy.mainCoverUrl = media.imageUrl(remote) }
        return copy
    }

    /// Rebuilds loopback URLs after a restart; persisted items keep upstream URLs.
    static func rehydrateQueueItem(_ item: QueueItem, media: MediaServer) -> QueueItem {
        func mediaUrl(_ stored: String?, _ fallback: String) -> String {
            guard let stored, !stored.isEmpty else { return fallback }
            if stored.hasPrefix("local:") { return media.localUrl(String(stored.dropFirst(6))) }
            return media.streamUrl(stored)
        }
        var copy = item
        copy.url = item.remoteUrl.isEmpty ? item.url : mediaUrl(item.remoteUrl, item.url)
        if let cover = item.coverRemoteUrl as String?, !cover.isEmpty {
            copy.coverUrl = cover.hasPrefix("local:")
                ? media.localUrl(String(cover.dropFirst(6)))
                : media.imageUrl(cover)
        }
        if var subtitle = item.subtitle {
            subtitle.url = mediaUrl(subtitle.remoteUrl, subtitle.url)
            copy.subtitle = subtitle
        }
        return copy
    }
}
