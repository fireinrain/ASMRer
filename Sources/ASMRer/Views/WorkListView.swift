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
        PageHeader(
            title: title,
            subtitle: total > 0 ? Format.count(total) : nil
        ) {
            HStack(spacing: 8) {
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
                    .frame(maxWidth: 110)
                    .help(model.t("排序方式"))
                }
                if let extra { extra }
                IconButton(systemName: "arrow.clockwise", size: 12, tooltip: model.t("刷新"), action: onRefresh)
            }
        }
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
        AlbumGrid(
            model: model, player: player, works: works,
            onLoadMore: onLoadMore, onRemoveFromPlaylist: onRemoveFromPlaylist
        )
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
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 148, maximum: 232), spacing: 18, alignment: .top)],
            alignment: .leading, spacing: 20
        ) {
            ForEach(0..<8, id: \.self) { _ in
                VStack(alignment: .leading, spacing: 7) {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Theme.cardHover)
                        .aspectRatio(1, contentMode: .fit)
                    RoundedRectangle(cornerRadius: 3).fill(Theme.cardHover).frame(height: 10)
                    RoundedRectangle(cornerRadius: 3).fill(Theme.cardHover.opacity(0.6))
                        .frame(width: 90, height: 9)
                }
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
