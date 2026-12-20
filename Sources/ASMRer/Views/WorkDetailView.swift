import SwiftUI

// MARK: - Album page

struct WorkDetailView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var player: PlayerController
    var payload: DetailPayload

    @State private var selectedGroup: String
    @State private var showSimilar = false
    @State private var similarWorks: [WorkSummary] = []
    @State private var similarLoading = false
    @State private var similarError: String?
    @State private var similarCache: [Int: [WorkSummary]] = [:]

    init(model: AppModel, player: PlayerController, payload: DetailPayload) {
        self.model = model
        self.player = player
        self.payload = payload
        _selectedGroup = State(initialValue: payload.tracks.selectedGroup)
    }

    private var work: WorkSummary { payload.work.summary }

    private var selectedResources: [MediaResource] {
        payload.tracks.groups.first { $0.key == selectedGroup }?.resources ?? []
    }

    private var selectedMediaCount: Int {
        selectedResources.filter { $0.kind == .audio || $0.kind == .video }.count
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            if !payload.review.reviewText.isEmpty { description }
            commentsEntry
            groupTabs
            if showSimilar {
                similarSection
            } else {
                trackTable
            }
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .top, spacing: 16) {
            ZStack {
                Rectangle().fill(Theme.field)
                if !work.coverUrl.isEmpty {
                    RemoteImage(url: work.coverUrl)
                } else {
                    Image(systemName: "music.note")
                        .font(.system(size: 30))
                        .foregroundStyle(Theme.textMuted)
                }
            }
            .frame(width: 132, height: 132)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .shadow(color: .black.opacity(0.16), radius: 12, y: 5)

            VStack(alignment: .leading, spacing: 5) {
                Text(work.title)
                    .font(.system(size: 22, weight: .bold))
                    .tracking(-0.3)
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(3)
                    .multilineTextAlignment(.leading)

                HStack(spacing: 7) {
                    Text(work.circleName.isEmpty ? model.t("未知社团") : work.circleName)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                    if work.nsfw { R18Chip() }
                }

                HStack(spacing: 8) {
                    SourceIdBadge(id: work.sourceId)
                    Text(headerMeta)
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.textMuted)
                        .lineLimit(1)
                }

                HStack(spacing: 8) {
                    Button {
                        model.playWork(payload)
                    } label: {
                        Label(model.t("播放"), systemImage: "play.fill")
                            .font(.system(size: 12, weight: .semibold))
                            .padding(.horizontal, 8)
                    }
                    .buttonStyle(.borderedProminent)
                    .buttonBorderShape(.capsule)
                    .controlSize(.regular)
                    .disabled(!hasMedia)

                    Button {
                        if model.requireAccount() { model.playlistTarget = work }
                    } label: {
                        Label(model.t("添加到歌单"), systemImage: "plus")
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                    .controlSize(.regular)
                    .tint(Theme.accentColor)

                    Menu {
                        Button(model.t("收藏（标记 / 评论）")) {
                            model.openFavorite(work, review: payload.review)
                        }
                        Button(model.t("打包下载")) { model.startDownload(payload) }
                        Button(model.t("在浏览器打开")) { model.openExternal(work.sourceUrl) }
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(Theme.textSecondary)
                            .frame(width: 28, height: 28)
                            .background(Theme.tile)
                            .clipShape(Circle())
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                }
                .padding(.top, 6)
            }
            Spacer(minLength: 0)
        }
    }

    private var headerMeta: String {
        var parts: [String] = []
        if let tag = work.tags.first { parts.append(tag) }
        if !work.release.isEmpty { parts.append(String(work.release.prefix(4))) }
        parts.append("\(selectedMediaCount) \(model.t("首音轨"))")
        if work.rating > 0 { parts.append(String(format: "★ %.1f", work.rating)) }
        return parts.joined(separator: " · ")
    }

    private var description: some View {
        Text(payload.review.reviewText)
            .font(.system(size: 11.5))
            .foregroundStyle(Theme.textSecondary)
            .lineSpacing(3)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 12)
    }

    private var commentsEntry: some View {
        Button {
            model.dlsiteTarget = work
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "bubble.left.and.bubble.right").font(.system(size: 9))
                Text(model.t("DLsite 评论")).font(.system(size: 10.5, weight: .medium))
                if work.reviewCount > 0 {
                    Text("\(work.reviewCount)")
                        .font(.system(size: 9.5, weight: .semibold))
                        .padding(.horizontal, 4)
                        .frame(height: 14)
                        .background(Theme.accentColor.opacity(0.12))
                        .clipShape(Capsule())
                }
                Image(systemName: "chevron.right").font(.system(size: 8, weight: .bold))
            }
            .foregroundStyle(Theme.accentColor)
            .padding(.top, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(work.sourceId.isEmpty)
        .opacity(work.sourceId.isEmpty ? 0.4 : 1)
    }

    private var hasMedia: Bool {
        payload.tracks.groups.contains { $0.kind == .media && !$0.resources.isEmpty }
    }

    // MARK: Group tabs

    private var groupTabs: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 18) {
                ForEach(payload.tracks.groups) { group in
                    let active = !showSimilar && selectedGroup == group.key
                    underlineTab(
                        title: group.title,
                        count: group.resources.count,
                        active: active
                    ) {
                        showSimilar = false
                        selectedGroup = group.key
                    }
                }
                underlineTab(
                    title: model.t("相似推荐"), count: nil, active: showSimilar, icon: "sparkles"
                ) {
                    showSimilar = true
                    Task { await loadSimilar() }
                }
            }
            .padding(.top, 14)
        }
        .overlay(alignment: .bottom) {
            Rectangle().fill(Theme.hairline).frame(height: 1)
        }
        .padding(.bottom, 6)
    }

    private func underlineTab(
        title: String, count: Int?, active: Bool, icon: String? = nil, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                HStack(spacing: 3) {
                    if let icon { Image(systemName: icon).font(.system(size: 8)) }
                    Text(title)
                    if let count {
                        Text("\(count)").font(.system(size: 8.5)).opacity(0.7)
                    }
                }
                .font(.system(size: 11.5, weight: active ? .semibold : .regular))
                .foregroundStyle(active ? Theme.accentColor : Theme.textSecondary)
                Rectangle()
                    .fill(active ? Theme.accentColor : .clear)
                    .frame(height: 2)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: Track table

    private var trackTable: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Text("#").frame(width: 22, alignment: .leading)
                Text(model.t("歌曲"))
                Spacer()
                Text(model.t("时长"))
            }
            .font(.system(size: 9, weight: .semibold))
            .foregroundStyle(Theme.textMuted)
            .padding(.horizontal, 8)
            .padding(.bottom, 5)
            .overlay(alignment: .bottom) {
                Rectangle().fill(Theme.hairline).frame(height: 1)
            }

            if selectedResources.isEmpty {
                StateBlock(icon: "sparkles", text: model.t("这个作品暂时没有可展示的资源。"))
            }
            ForEach(Array(selectedResources.enumerated()), id: \.element.id) { index, resource in
                TrackRow(
                    model: model, player: player, resource: resource,
                    payload: payload, groupKey: selectedGroup, index: index
                )
            }
        }
    }

    // MARK: Similar

    private func loadSimilar() async {
        if let cached = similarCache[work.id] {
            similarWorks = cached
            return
        }
        similarLoading = true
        similarError = nil
        do {
            let raw = try await model.api.similarWorks(itemId: work.id)
            var works = (raw.works ?? []).map { Convert.toWorkSummary($0, media: model.media) }
            if model.settings.hideNsfw { works = works.filter { !$0.nsfw } }
            similarWorks = works
            similarCache[work.id] = works
        } catch {
            similarError = error.localizedDescription
        }
        similarLoading = false
    }

    @ViewBuilder
    private var similarSection: some View {
        if similarLoading {
            HStack(spacing: 5) {
                LoadingSpinner(size: 11)
                Text(model.t("正在获取相似推荐…")).smallText().mutedText()
            }
            .padding(8)
        } else if let similarError {
            VStack(alignment: .leading, spacing: 6) {
                FormError(text: similarError)
                Button(model.t("重试")) { Task { await loadSimilar() } }
                    .controlSize(.small)
            }
            .padding(8)
        } else if similarWorks.isEmpty {
            StateBlock(
                icon: "sparkles", text: model.t("当前作品无相似推荐。"),
                hint: model.t("登录并积累一些收听记录后再试试。")
            )
        } else {
            AlbumGrid(model: model, player: player, works: similarWorks)
                .padding(.top, 8)
        }
    }
}

// MARK: - Track row

struct TrackRow: View {
    @ObservedObject var model: AppModel
    @ObservedObject var player: PlayerController
    var resource: MediaResource
    var payload: DetailPayload
    var groupKey: String
    var index: Int

    @State private var hovering = false

    private var current: Bool {
        guard let item = player.state.current else { return false }
        return item.workId == resource.workId
            && (item.remoteUrl == resource.remoteUrl || item.trackTitle == resource.title
                || item.key.hasPrefix(resource.key))
    }

    private var playable: Bool { resource.kind == .audio || resource.kind == .video }

    var body: some View {
        HStack(spacing: 10) {
            ZStack {
                if current {
                    Image(systemName: "speaker.wave.2.fill")
                        .foregroundStyle(Theme.accentColor)
                } else if hovering && playable {
                    Image(systemName: "play.fill")
                        .foregroundStyle(Theme.textPrimary)
                } else {
                    Text("\(index + 1)")
                        .monospacedDigit()
                        .foregroundStyle(Theme.textMuted)
                }
            }
            .font(.system(size: 10))
            .frame(width: 22)

            VStack(alignment: .leading, spacing: 2) {
                Text(resource.title)
                    .font(.system(size: 12))
                    .foregroundStyle(current ? Theme.accentColor : Theme.textPrimary)
                    .lineLimit(1)

                HStack(spacing: 8) {
                    Text((resource.format.isEmpty ? resource.kind.rawValue : resource.format).uppercased())
                    if resource.size > 0 { Text(Format.bytes(Int64(resource.size))) }
                    if resource.subtitle != nil {
                        HStack(spacing: 1) {
                            Image(systemName: "captions.bubble").font(.system(size: 7))
                            Text(model.t("字幕"))
                        }
                    }
                    if current { Text(model.t("正在播放")).foregroundStyle(Theme.accentColor) }
                }
                .font(.system(size: 9.5))
                .foregroundStyle(Theme.textMuted)
            }

            Spacer(minLength: 0)

            if resource.duration > 0 {
                Text(Format.duration(resource.duration))
                    .font(.system(size: 10).monospacedDigit())
                    .foregroundStyle(Theme.textMuted)
            }

            Menu {
                Button(model.t("播放")) { model.openResource(resource, payload: payload) }
                Button(model.t("加入队列")) { model.enqueueGroup(payload, groupKey: groupKey) }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(Theme.textMuted)
                    .frame(width: 18, height: 16)
                    .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .opacity(hovering ? 1 : 0)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 7)
        .background(current ? Theme.accentColor.opacity(0.09) : hovering ? Theme.cardHover : .clear)
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture { model.openResource(resource, payload: payload) }
    }
}

// MARK: - Flow layout

/// Wrapping horizontal layout used for chips and tag clouds.
struct FlowLayout: Layout {
    var spacing: CGFloat = 4

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var maxX: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            maxX = max(maxX, x - spacing)
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: maxX, height: y + rowHeight)
    }

    func placeSubviews(
        in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
    ) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}
