import SwiftUI

// MARK: - Generic list page

struct WorkListView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var player: PlayerController
    var tab: Tab

    private var state: ListState { model.lists[tab] ?? ListState() }

    var body: some View {
        VStack(spacing: 0) {
            ListHeader(
                model: model,
                title: model.t(tab.label),
                total: state.total,
                showSort: tab == .latest,
                onRefresh: { Task { await model.refreshCurrentList() } }
            )
            if tab == .favorites {
                FavoritesFilterBar(model: model)
            }
            if tab == .favorites && model.user.isGuest {
                GuestBlock(
                    model: model,
                    text: "登录 asmr.one 账号后即可查看和使用收藏。"
                )
            } else if tab == .history && model.historyEntries.isEmpty && state.loaded {
                StateBlock(icon: "clock.arrow.circlepath", text: model.t("这里还没有作品。"),
                           hint: model.t("换个关键词或分类试试。"))
            } else if let error = state.error, state.works.isEmpty {
                StateBlock(
                    icon: "exclamationmark.triangle", text: error, error: true,
                    actionTitle: model.t("重试"),
                    action: { Task { await model.loadList(tab, reset: true) } }
                )
            } else if !state.loaded && state.loading {
                SkeletonList()
            } else if state.works.isEmpty {
                StateBlock(icon: "music.note", text: model.t("这里还没有作品。"),
                           hint: state.total == 0 ? model.t("换个关键词或分类试试。") : nil)
            } else {
                WorkRows(
                    model: model, player: player, works: state.works,
                    onLoadMore: state.hasMore ? { Task { await model.loadList(tab) } } : nil
                )
                ListFooter(
                    model: model, state: state,
                    onLoadMore: { Task { await model.loadList(tab) } }
                )
            }
        }
    }
}

// MARK: - Header

struct ListHeader: View {
    @ObservedObject var model: AppModel
    var title: String
    var total: Int
    var showSort = false
    var onRefresh: () -> Void
    var extra: AnyView?

    init(
        model: AppModel, title: String, total: Int, showSort: Bool = false,
        onRefresh: @escaping () -> Void, extra: AnyView? = nil
    ) {
        self.model = model
        self.title = title
        self.total = total
        self.showSort = showSort
        self.onRefresh = onRefresh
        self.extra = extra
    }

    var body: some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)
            if total > 0 {
                Text(Format.count(total))
                    .font(.system(size: 9.5))
                    .foregroundStyle(Theme.textMuted)
            }
            Spacer()
            if showSort {
                Picker("", selection: Binding(
                    get: { model.latestOrder },
                    set: { value in Task { await model.reloadLatest(order: value) } }
                )) {
                    ForEach(model.sortOrders, id: \.self) { order in
                        Text(model.sortOrderLabel(order)).tag(order)
                    }
                }
                .labelsHidden()
                .controlSize(.mini)
                .frame(maxWidth: 96)
                .help(model.t("排序方式"))
            }
            if let extra { extra }
            IconButton(systemName: "arrow.clockwise", size: 12, tooltip: model.t("刷新"), action: onRefresh)
        }
        .padding(.vertical, 2)
        .padding(.bottom, 5)
    }
}

// MARK: - Rows

struct WorkRows: View {
    @ObservedObject var model: AppModel
    @ObservedObject var player: PlayerController
    var works: [WorkSummary]
    var onLoadMore: (() -> Void)?
    var onRemoveFromPlaylist: ((WorkSummary) -> Void)?

    var body: some View {
        LazyVStack(spacing: 0) {
            ForEach(Array(works.enumerated()), id: \.element.id) { index, work in
                WorkCard(
                    model: model, player: player, work: work,
                    onRemoveFromPlaylist: onRemoveFromPlaylist
                )
                .onAppear {
                    if index == works.count - 1 { onLoadMore?() }
                }
            }
        }
    }
}

struct WorkCard: View {
    @ObservedObject var model: AppModel
    @ObservedObject var player: PlayerController
    var work: WorkSummary
    var onRemoveFromPlaylist: ((WorkSummary) -> Void)?

    @State private var hovering = false

    private var playing: Bool { player.state.current?.workId == work.id }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            cover
            VStack(alignment: .leading, spacing: 2) {
                titleLine
                Text(work.circleName.isEmpty ? (work.vas.first ?? model.t("未知社团")) : work.circleName)
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.textMuted)
                    .lineLimit(1)
                tagLine
                metaLine
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            actions
        }
        .padding(5)
        .background(playing ? Theme.accentColor.opacity(0.14) : hovering ? Theme.cardHover : .clear)
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .stroke(playing ? Theme.accentColor.opacity(0.25) : .clear, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .contentShape(Rectangle())
        .onTapGesture { Task { await model.openDetail(work.id) } }
        .onHover { hovering = $0 }
        .help(work.title)
    }

    private var cover: some View {
        ZStack {
            Rectangle().fill(Theme.field)
            if !work.coverUrl.isEmpty {
                RemoteImage(url: work.coverUrl)
            } else {
                Image(systemName: "music.note").font(.system(size: 22)).foregroundStyle(Theme.textMuted)
            }
            if hovering || playing {
                Button {
                    Task { await model.playWorkById(work.id) }
                } label: {
                    ZStack {
                        Circle().fill(Color.black.opacity(0.55)).frame(width: 28, height: 28)
                        Image(systemName: "play.fill").font(.system(size: 12)).foregroundStyle(.white)
                    }
                }
                .buttonStyle(.plain)
                .opacity(hovering || playing ? 1 : 0)
            }
            if let rating = work.userRating, rating > 0 {
                VStack {
                    HStack {
                        Spacer()
                        Image(systemName: "star.fill")
                            .font(.system(size: 9))
                            .foregroundStyle(Color(hex: "#6fd0a2"))
                            .frame(width: 16, height: 16)
                            .background(Color.black.opacity(0.62))
                            .clipShape(RoundedRectangle(cornerRadius: 3))
                    }
                    Spacer()
                }
                .padding(2)
                .help("已收藏 · \(rating) 星")
            }
            if work.duration > 0 {
                VStack {
                    Spacer()
                    HStack {
                        Spacer()
                        Text(Format.duration(Double(work.duration)))
                            .font(.system(size: 8.5))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 3)
                            .background(Color.black.opacity(0.66))
                            .clipShape(RoundedRectangle(cornerRadius: 2))
                    }
                }
                .padding(2)
            }
        }
        .frame(width: 62, height: 62)
        .clipShape(RoundedRectangle(cornerRadius: 5))
    }

    private var titleLine: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            if playing { PulseDot() }
            Text(work.title)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(playing ? Theme.accentColor : Theme.textPrimary)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
        }
    }

    private var tagLine: some View {
        HStack(spacing: 3) {
            if work.nsfw { R18Chip() }
            if work.hasSubtitle {
                Chip(text: model.t("字幕"), icon: "captions.bubble")
            }
            ForEach(work.tags.prefix(2), id: \.self) { tag in
                Chip(text: tag)
            }
            Spacer(minLength: 0)
        }
        .frame(height: 16)
        .clipped()
    }

    private var metaLine: some View {
        HStack(spacing: 7) {
            SourceIdBadge(id: work.sourceId)
            if work.rating > 0 {
                HStack(spacing: 1) {
                    Image(systemName: "star").font(.system(size: 8))
                    Text(String(format: "%.1f", work.rating))
                }
                .font(.system(size: 9))
                .foregroundStyle(Theme.textMuted)
            }
            if work.dlCount > 0 {
                HStack(spacing: 1) {
                    Image(systemName: "arrow.down").font(.system(size: 8))
                    Text(Format.count(work.dlCount))
                }
                .font(.system(size: 9))
                .foregroundStyle(Theme.textMuted)
            }
            if !work.release.isEmpty {
                Text(Format.date(work.release))
                    .font(.system(size: 9))
                    .foregroundStyle(Theme.textMuted)
                    .lineLimit(1)
            }
        }
    }

    private var actions: some View {
        VStack(spacing: 3) {
            IconButton(
                systemName: "folder.badge.plus", size: 13,
                tooltip: model.t("添加到列表")
            ) {
                if model.requireAccount() { model.playlistTarget = work }
            }
            .opacity(hovering ? 1 : 0.32)

            IconButton(
                systemName: model.isFavorite(work.id) ? "heart.fill" : "heart",
                size: 13,
                active: model.isFavorite(work.id),
                tooltip: model.isFavorite(work.id)
                    ? model.t("查看 / 修改收藏") : model.t("收藏（标记 / 评论）")
            ) {
                model.openFavorite(work)
            }
            .opacity(hovering || model.isFavorite(work.id) ? 1 : 0.32)

            if let onRemoveFromPlaylist {
                IconButton(systemName: "trash", size: 13, tooltip: model.t("从列表移除")) {
                    onRemoveFromPlaylist(work)
                }
            }
        }
        .padding(.top, 1)
    }
}

// MARK: - Footer / skeleton

struct ListFooter: View {
    @ObservedObject var model: AppModel
    var state: ListState
    var onLoadMore: () -> Void

    var body: some View {
        Group {
            if state.loading {
                HStack(spacing: 5) {
                    LoadingSpinner(size: 11)
                    Text(model.t("加载中…")).font(.system(size: 10)).foregroundStyle(Theme.textMuted)
                }
                .padding(10)
            } else if state.hasMore {
                Button(model.t("加载更多（\(state.works.count)/\(state.total)）"), action: onLoadMore)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .padding(10)
            } else if !state.works.isEmpty {
                Text(model.t("已经到底了 · 共 \(state.total) 个作品"))
                    .font(.system(size: 9.5))
                    .foregroundStyle(Theme.textMuted)
                    .padding(10)
            }
        }
        .frame(maxWidth: .infinity)
    }
}

struct SkeletonList: View {
    var body: some View {
        VStack(spacing: 0) {
            ForEach(0..<6, id: \.self) { _ in
                HStack(alignment: .top, spacing: 8) {
                    RoundedRectangle(cornerRadius: 5)
                        .fill(Theme.cardHover)
                        .frame(width: 62, height: 62)
                    VStack(alignment: .leading, spacing: 6) {
                        RoundedRectangle(cornerRadius: 3).fill(Theme.cardHover).frame(height: 10)
                        RoundedRectangle(cornerRadius: 3).fill(Theme.cardHover.opacity(0.7))
                            .frame(width: 140, height: 9)
                        RoundedRectangle(cornerRadius: 3).fill(Theme.cardHover.opacity(0.5))
                            .frame(width: 90, height: 8)
                    }
                    Spacer()
                }
                .padding(5)
            }
        }
        .padding(.top, 4)
    }
}

// MARK: - Favorites filter / guest block

struct FavoritesFilterBar: View {
    @ObservedObject var model: AppModel

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                FilterChip(text: model.t("全部"), active: model.favoriteFilter == nil) {
                    Task { await model.setFavoriteFilter(nil) }
                }
                ForEach(ReviewProgress.allCases, id: \.self) { progress in
                    FilterChip(
                        text: model.t(progress.label),
                        active: model.favoriteFilter == progress
                    ) {
                        Task {
                            await model.setFavoriteFilter(
                                model.favoriteFilter == progress ? nil : progress
                            )
                        }
                    }
                }
            }
            .padding(.horizontal, 8)
            .padding(.bottom, 6)
        }
    }
}

struct GuestBlock: View {
    @ObservedObject var model: AppModel
    var text: String

    var body: some View {
        StateBlock(
            icon: "person.crop.circle", text: model.t(text),
            actionTitle: model.t("登录"),
            action: { model.loginOpen = true }
        )
    }
}
