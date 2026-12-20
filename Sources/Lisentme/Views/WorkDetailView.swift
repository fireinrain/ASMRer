import SwiftUI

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

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            toolbar
            hero
            tagCloud
            if payload.review.hasReview { reviewSummary }
            actionRow
            groupTabs
            if showSimilar {
                similarPanel
            } else {
                resourceList
            }
        }
    }

    // MARK: Toolbar

    private var toolbar: some View {
        HStack(spacing: 4) {
            IconButton(systemName: "chevron.left", size: 15, tooltip: model.t("返回")) {
                model.closeDetail()
            }
            Text(model.t("作品详情"))
                .font(.system(size: 11))
                .foregroundStyle(Theme.textMuted)
            Spacer()
            IconButton(systemName: "folder.badge.plus", size: 14, tooltip: model.t("添加到列表")) {
                if model.requireAccount() { model.playlistTarget = work }
            }
            IconButton(
                systemName: payload.favorite ? "heart.fill" : "heart", size: 14,
                active: payload.favorite,
                tooltip: payload.favorite ? model.t("查看 / 修改收藏") : model.t("收藏（标记 / 评论）")
            ) {
                model.openFavorite(work, review: payload.review)
            }
        }
        .padding(.bottom, 6)
    }

    // MARK: Hero

    private var hero: some View {
        HStack(alignment: .top, spacing: 10) {
            ZStack {
                Rectangle().fill(Theme.field)
                if !work.coverUrl.isEmpty { RemoteImage(url: work.coverUrl) }
            }
            .frame(width: 92, height: 92)
            .clipShape(RoundedRectangle(cornerRadius: 6))

            VStack(alignment: .leading, spacing: 4) {
                Text(work.title)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(4)
                    .multilineTextAlignment(.leading)
                HStack(spacing: 5) {
                    Text(work.circleName.isEmpty ? model.t("未知社团") : work.circleName)
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.textMuted)
                        .lineLimit(1)
                    if work.nsfw { R18Chip() }
                }
                HStack(spacing: 8) {
                    SourceIdBadge(id: work.sourceId)
                    if work.rating > 0 {
                        HStack(spacing: 1) {
                            Image(systemName: "star").font(.system(size: 8))
                            Text(String(format: "%.1f", work.rating))
                        }
                    }
                    if work.dlCount > 0 {
                        HStack(spacing: 1) {
                            Image(systemName: "arrow.down").font(.system(size: 8))
                            Text(Format.count(work.dlCount))
                        }
                    }
                    if !work.release.isEmpty { Text(Format.date(work.release)) }
                }
                .font(.system(size: 9.5))
                .foregroundStyle(Theme.textMuted)
            }
            Spacer(minLength: 0)
        }
    }

    private var tagCloud: some View {
        VStack(alignment: .leading, spacing: 5) {
            if !payload.work.tagDetails.isEmpty {
                FlowLayout(spacing: 3) {
                    ForEach(payload.work.tagDetails) { tag in
                        Chip(text: tag.name)
                    }
                }
                .padding(.top, 8)
            }
            if !payload.work.vaDetails.isEmpty {
                HStack(spacing: 4) {
                    Text(model.t("声优"))
                        .font(.system(size: 9.5))
                        .foregroundStyle(Theme.textMuted.opacity(0.8))
                    Text(payload.work.vaDetails.map(\.name).joined(separator: " / "))
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.textSecondary)
                }
            }
        }
    }

    private var reviewSummary: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(model.t("我的收藏"))
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(Theme.textMuted)
                if let progress = payload.review.progress {
                    Chip(text: model.t(progress.label), tint: Theme.accentColor,
                         background: Theme.accentColor.opacity(0.14))
                }
                StarRow(rating: payload.review.rating, size: 10)
            }
            if !payload.review.reviewText.isEmpty {
                Text(payload.review.reviewText)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textSecondary)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card)
        .overlay(alignment: .leading) {
            Rectangle().fill(Theme.accentColor).frame(width: 2)
        }
        .overlay(RoundedRectangle(cornerRadius: 4).stroke(Theme.border, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .padding(.vertical, 6)
    }

    // MARK: Actions

    private var hasMedia: Bool {
        payload.tracks.groups.contains { $0.kind == .media && !$0.resources.isEmpty }
    }

    private var actionRow: some View {
        HStack(spacing: 5) {
            Button {
                model.playWork(payload)
            } label: {
                Label(model.t("播放全部"), systemImage: "play.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
            .disabled(!hasMedia)

            Button {
                model.enqueueWork(payload)
            } label: {
                Label(model.t("加入队列"), systemImage: "text.badge.plus")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(!hasMedia)

            Button {
                model.startDownload(payload)
            } label: {
                Image(systemName: "arrow.down.circle")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .help(model.t("打包下载全部媒体文件"))

            Button {
                model.openExternal(work.sourceUrl)
            } label: {
                Image(systemName: "arrow.up.right.square")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .help(model.t("在浏览器打开"))
        }
        .padding(.vertical, 7)
    }

    // MARK: Groups

    private var groupTabs: some View {
        FlowLayout(spacing: 4) {
            ForEach(payload.tracks.groups) { group in
                let active = !showSimilar && selectedGroup == group.key
                Button {
                    showSimilar = false
                    selectedGroup = group.key
                } label: {
                    HStack(spacing: 3) {
                        Text(group.title)
                        Text("\(group.resources.count)")
                            .font(.system(size: 8.5))
                            .opacity(0.75)
                    }
                    .font(.system(size: 10))
                    .foregroundStyle(active ? .white : Theme.textSecondary)
                    .padding(.horizontal, 7)
                    .frame(height: 20)
                    .background(active ? Theme.accentColor : .clear)
                    .overlay(
                        RoundedRectangle(cornerRadius: 4)
                            .stroke(active ? Theme.accentColor : Theme.border, lineWidth: 1)
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 4))
                }
                .buttonStyle(.plain)
            }
            Button {
                showSimilar = true
                Task { await loadSimilar() }
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: "sparkles").font(.system(size: 9))
                    Text(model.t("相似推荐"))
                }
                .font(.system(size: 10))
                .foregroundStyle(showSimilar ? .white : Theme.textSecondary)
                .padding(.horizontal, 7)
                .frame(height: 20)
                .background(showSimilar ? Theme.accentColor : .clear)
                .overlay(
                    RoundedRectangle(cornerRadius: 4)
                        .stroke(showSimilar ? Theme.accentColor : Theme.border, lineWidth: 1)
                )
                .clipShape(RoundedRectangle(cornerRadius: 4))
            }
            .buttonStyle(.plain)
        }
        .padding(.bottom, 6)
    }

    // MARK: Resources

    private var resourceList: some View {
        LazyVStack(spacing: 0) {
            if selectedResources.isEmpty {
                StateBlock(icon: "sparkles", text: model.t("这个作品暂时没有可展示的资源。"))
            }
            ForEach(selectedResources) { resource in
                ResourceRow(model: model, player: player, resource: resource, payload: payload)
            }
        }
    }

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

    private var similarPanel: some View {
        VStack(alignment: .leading, spacing: 4) {
            if similarLoading {
                HStack(spacing: 5) {
                    LoadingSpinner(size: 11)
                    Text(model.t("正在获取相似推荐…")).smallText().mutedText()
                }
                .padding(8)
            } else if let similarError {
                FormError(text: similarError).padding(8)
            } else if similarWorks.isEmpty {
                StateBlock(
                    icon: "sparkles", text: model.t("当前作品无相似推荐。"),
                    hint: model.t("登录并积累一些收听记录后再试试。")
                )
            } else {
                ForEach(similarWorks) { similar in
                    Button {
                        Task { await model.openDetail(similar.id) }
                    } label: {
                        HStack(spacing: 7) {
                            ZStack {
                                Rectangle().fill(Theme.field)
                                if !similar.coverUrl.isEmpty { RemoteImage(url: similar.coverUrl) }
                            }
                            .frame(width: 38, height: 38)
                            .clipShape(RoundedRectangle(cornerRadius: 4))
                            VStack(alignment: .leading, spacing: 1) {
                                Text(similar.title)
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(Theme.textPrimary)
                                    .lineLimit(1)
                                Text(
                                    [similar.circleName.isEmpty ? nil : similar.circleName,
                                     similar.tags.prefix(2).joined(separator: " / ")]
                                        .compactMap { $0 }.joined(separator: " · ")
                                )
                                .font(.system(size: 9.5))
                                .foregroundStyle(Theme.textMuted)
                                .lineLimit(1)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 10))
                                .foregroundStyle(Theme.textMuted)
                        }
                        .padding(5)
                        .background(Theme.card)
                        .overlay(RoundedRectangle(cornerRadius: 5).stroke(Theme.border, lineWidth: 1))
                        .clipShape(RoundedRectangle(cornerRadius: 5))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

// MARK: - Resource row

struct ResourceRow: View {
    @ObservedObject var model: AppModel
    @ObservedObject var player: PlayerController
    var resource: MediaResource
    var payload: DetailPayload

    @State private var hovering = false

    private var current: Bool {
    guard let item = player.state.current else { return false }
        return item.workId == resource.workId
            && (item.remoteUrl == resource.remoteUrl || item.trackTitle == resource.title
                || item.key.hasPrefix(resource.key))
    }

    private var icon: String {
        if resource.kind == .video { return "film" }
        switch resource.kind {
        case .audio: return "play.fill"
        case .text: return "doc.text"
        case .image: return "photo"
        default: return "doc.questionmark"
        }
    }

    var body: some View {
        Button {
            model.openResource(resource, payload: payload)
        } label: {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 12))
                    .foregroundStyle(hovering ? Theme.accentColor : Theme.textMuted)
                    .frame(width: 16)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 4) {
                        if current { PulseDot() }
                        Text(resource.title)
                            .font(.system(size: 11))
                            .foregroundStyle(current ? Theme.accentColor : Theme.textPrimary)
                            .lineLimit(1)
                    }
                    HStack(spacing: 7) {
                        Text((resource.format.isEmpty ? resource.kind.rawValue : resource.format).uppercased())
                        if resource.duration > 0 {
                            HStack(spacing: 1) {
                                Image(systemName: "clock").font(.system(size: 7))
                                Text(Format.duration(resource.duration))
                            }
                        }
                        if resource.size > 0 { Text(Format.bytes(Int64(resource.size))) }
                        if resource.subtitle != nil {
                            HStack(spacing: 1) {
                                Image(systemName: "captions.bubble").font(.system(size: 7))
                                Text(model.t("字幕"))
                            }
                        }
                        if current { Text(model.t("正在播放")).foregroundStyle(Theme.accentColor) }
                    }
                    .font(.system(size: 9))
                    .foregroundStyle(Theme.textMuted)
                }
                Spacer(minLength: 0)
                Image(systemName: canPlay ? "play.fill" : "eye")
                    .font(.system(size: 10))
                    .foregroundStyle(hovering ? Theme.accentColor : Theme.textMuted)
                    .opacity(hovering || canPlay ? 1 : 0)
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 6)
            .background(hovering ? Theme.cardHover : .clear)
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .overlay(alignment: .bottom) {
                Rectangle().fill(Color.gray.opacity(0.08)).frame(height: 1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }

    private var canPlay: Bool { resource.kind == .audio || resource.kind == .video }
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
