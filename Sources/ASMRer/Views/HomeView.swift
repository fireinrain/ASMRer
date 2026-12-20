import SwiftUI

// MARK: - Home

/// Editorial home page: a wide featured banner, a recommendation shelf and
/// the recently played shelf, mirroring the design.
struct HomeView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var player: PlayerController

    @State private var heroIndex = 0

    private var state: ListState { model.lists[.recommend] ?? ListState() }
    private var works: [WorkSummary] { state.works }
    private var featured: [WorkSummary] { Array(works.prefix(5)) }
    private var history: [HistoryEntry] { Array(model.historyEntries.prefix(12)) }

    private var heroPosition: Int {
        guard !featured.isEmpty else { return 0 }
        return min(heroIndex, featured.count - 1)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let error = state.error, works.isEmpty {
                StateBlock(
                    icon: "exclamationmark.triangle", text: error, error: true,
                    actionTitle: model.t("重试"),
                    action: { Task { await model.loadList(.recommend, reset: true) } }
                )
            } else if !state.loaded && works.isEmpty {
                heroSkeleton
            } else if works.isEmpty {
                StateBlock(
                    icon: "music.note", text: model.t("这里还没有作品。"),
                    hint: model.t("换个关键词或分类试试。")
                )
            } else {
                if !featured.isEmpty { hero }

                SectionHeading(
                    title: model.t("为你推荐"),
                    action: state.hasMore ? model.t("查看更多") : nil,
                    onAction: state.hasMore ? { Task { await model.loadList(.recommend) } } : nil
                )
                recommendShelf

                if !history.isEmpty {
                    SectionHeading(
                        title: model.t("最近播放"),
                        action: model.t("查看全部"),
                        onAction: { model.selectTab(.history) }
                    )
                    historyShelf
                }

                ListFooter(model: model, state: state, onLoadMore: {
                    Task { await model.loadList(.recommend) }
                })
            }
        }
    }

    // MARK: Hero

    private var hero: some View {
        let work = featured[heroPosition]
        return VStack(alignment: .leading, spacing: 6) {
            Text(work.title)
                .font(.system(size: 23, weight: .bold))
                .foregroundStyle(.white)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
            Text(
                [work.circleName.isEmpty ? nil : work.circleName,
                 work.tags.first, work.release.isEmpty ? nil : String(work.release.prefix(4))]
                    .compactMap { $0 }.joined(separator: " · ")
            )
            .font(.system(size: 12))
            .foregroundStyle(.white.opacity(0.78))
            .lineLimit(1)

            Spacer(minLength: 0)

            HStack(spacing: 10) {
                Button {
                    Task { await model.playWorkById(work.id) }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "play.fill").font(.system(size: 10, weight: .bold))
                        Text(model.t("播放全部")).font(.system(size: 12, weight: .semibold))
                    }
                    .foregroundStyle(.black)
                    .padding(.horizontal, 16)
                    .frame(height: 32)
                    .background(.white)
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)

                Button {
                    model.openFavorite(work)
                } label: {
                    Image(systemName: model.isFavorite(work.id) ? "heart.fill" : "heart")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 32, height: 32)
                        .background(.white.opacity(0.18))
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
                .help(model.t("收藏（标记 / 评论）"))
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: 224, alignment: .topLeading)
        .background(heroBackground(for: work))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(alignment: .bottomTrailing) { heroNavigation }
        .contentShape(Rectangle())
        .onTapGesture { Task { await model.openDetail(work.id) } }
    }

    private func heroBackground(for work: WorkSummary) -> some View {
        GeometryReader { geometry in
            ZStack {
                Group {
                    if !work.mainCoverUrl.isEmpty {
                        RemoteImage(url: work.mainCoverUrl)
                    } else {
                        RemoteImage(url: work.coverUrl)
                    }
                }
                .frame(width: geometry.size.width, height: geometry.size.height)
                .clipped()

                LinearGradient(
                    colors: [.black.opacity(0.62), .black.opacity(0.18), .black.opacity(0.42)],
                    startPoint: .leading, endPoint: .trailing
                )
                LinearGradient(
                    colors: [.black.opacity(0.42), .clear, .black.opacity(0.35)],
                    startPoint: .top, endPoint: .bottom
                )
            }
        }
    }

    private var heroNavigation: some View {
        HStack(spacing: 7) {
            ForEach(featured.indices, id: \.self) { index in
                Capsule()
                    .fill(index == heroPosition ? .white : .white.opacity(0.4))
                    .frame(width: index == heroPosition ? 14 : 5, height: 5)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        withAnimation(.easeInOut(duration: 0.25)) { heroIndex = index }
                    }
            }
            Button {
                heroIndex = (heroPosition - 1 + featured.count) % featured.count
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 18, height: 18)
                    .background(.white.opacity(0.2))
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            Button {
                heroIndex = (heroPosition + 1) % featured.count
            } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 18, height: 18)
                    .background(.white.opacity(0.2))
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
        }
        .padding(14)
    }

    private var heroSkeleton: some View {
        RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(Theme.tile)
            .frame(height: 224)
            .overlay(alignment: .topLeading) {
                VStack(alignment: .leading, spacing: 8) {
                    RoundedRectangle(cornerRadius: 3).fill(Theme.cardHover).frame(width: 260, height: 20)
                    RoundedRectangle(cornerRadius: 3).fill(Theme.cardHover.opacity(0.7)).frame(width: 170, height: 11)
                }
                .padding(20)
            }
    }

    // MARK: Shelves

    private var recommendShelf: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: 14) {
                ForEach(works.count > 1 ? Array(works.dropFirst()) : works) { work in
                    ShelfCard(
                        coverUrl: work.coverUrl,
                        title: work.title,
                        subtitle: work.circleName.isEmpty
                            ? (work.vas.first ?? model.t("未知社团")) : work.circleName
                    ) {
                        Task { await model.openDetail(work.id) }
                    }
                }
            }
            .padding(.vertical, 2)
        }
    }

    private var historyShelf: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: 14) {
                ForEach(history) { entry in
                    ShelfCard(
                        coverUrl: entry.work.coverUrl,
                        title: entry.work.title,
                        subtitle: entry.trackTitle
                    ) {
                        Task { await model.openDetail(entry.work.id) }
                    }
                }
            }
            .padding(.vertical, 2)
        }
    }
}

// MARK: - Shelf card

/// Square card used by horizontal shelves.
struct ShelfCard: View {
    var coverUrl: String
    var title: String
    var subtitle: String
    var action: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 5) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Theme.tile)
                    if !coverUrl.isEmpty { RemoteImage(url: coverUrl) }
                }
                .aspectRatio(1, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                .shadow(color: .black.opacity(hovering ? 0.18 : 0.06), radius: hovering ? 10 : 4, y: hovering ? 5 : 2)
                .overlay {
                    if hovering {
                        ZStack {
                            RoundedRectangle(cornerRadius: 9, style: .continuous).fill(.black.opacity(0.24))
                            Image(systemName: "play.fill")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(width: 32, height: 32)
                                .background(.white.opacity(0.2))
                                .clipShape(Circle())
                        }
                    }
                }
                .scaleEffect(hovering ? 1.015 : 1)
                .animation(.easeOut(duration: 0.15), value: hovering)

                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                Text(subtitle)
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.textMuted)
                    .lineLimit(1)
            }
            .frame(width: 148)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(title)
    }
}
