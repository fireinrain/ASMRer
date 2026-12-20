import SwiftUI

// MARK: - Album grid

/// Responsive cover grid used by every work list. It replaces the old
/// dense row list with Apple Music style album cells.
struct AlbumGrid: View {
    @ObservedObject var model: AppModel
    @ObservedObject var player: PlayerController
    var works: [WorkSummary]
    var onLoadMore: (() -> Void)?
    var onRemoveFromPlaylist: ((WorkSummary) -> Void)?

    private let columns = [
        GridItem(.adaptive(minimum: 148, maximum: 232), spacing: 18, alignment: .top)
    ]

    var body: some View {
        LazyVGrid(columns: columns, alignment: .leading, spacing: 20) {
            ForEach(Array(works.enumerated()), id: \.element.id) { index, work in
                AlbumCard(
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

struct AlbumCard: View {
    @ObservedObject var model: AppModel
    @ObservedObject var player: PlayerController
    var work: WorkSummary
    var onRemoveFromPlaylist: ((WorkSummary) -> Void)?

    @State private var hovering = false

    private var playing: Bool { player.state.current?.workId == work.id }
    private var favorite: Bool { model.isFavorite(work.id) }

    private var subtitle: String {
        if !work.circleName.isEmpty { return work.circleName }
        return work.vas.first ?? model.t("未知社团")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            cover
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    if playing { PulseDot() }
                    Text(work.title)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(playing ? Theme.accentColor : Theme.textPrimary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textMuted)
                    .lineLimit(1)
            }
            .padding(.horizontal, 1)
        }
        .contentShape(Rectangle())
        .onTapGesture { Task { await model.openDetail(work.id) } }
        .onHover { hovering = $0 }
        .help(work.title)
        .contextMenu { menu }
    }

    private var cover: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.tile)
            if !work.coverUrl.isEmpty {
                RemoteImage(url: work.coverUrl)
            } else {
                Image(systemName: "music.note")
                    .font(.system(size: 30))
                    .foregroundStyle(Theme.textMuted)
            }

            if hovering || playing {
                Rectangle().fill(Color.black.opacity(0.24))
                Button {
                    Task { await model.playWorkById(work.id) }
                } label: {
                    ZStack {
                        Circle().fill(.white.opacity(0.92)).frame(width: 34, height: 34)
                        Image(systemName: "play.fill")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(.black)
                    }
                    .shadow(color: .black.opacity(0.25), radius: 6, y: 2)
                }
                .buttonStyle(.plain)
                .help(model.t("播放"))
            }

            badges
        }
        .aspectRatio(1, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(playing ? Theme.accentColor.opacity(0.5) : .clear, lineWidth: 1.5)
        )
        .shadow(color: .black.opacity(hovering ? 0.20 : 0.08), radius: hovering ? 12 : 4, y: hovering ? 6 : 2)
        .scaleEffect(hovering ? 1.012 : 1)
        .animation(.easeOut(duration: 0.16), value: hovering)
    }

    private var badges: some View {
        VStack {
            HStack(alignment: .top, spacing: 3) {
                if work.nsfw { R18Chip() }
                Spacer(minLength: 0)
                if favorite {
                    Image(systemName: "heart.fill")
                        .font(.system(size: 9))
                        .foregroundStyle(.white)
                        .frame(width: 17, height: 17)
                        .background(Theme.accentColor)
                        .clipShape(Circle())
                } else if work.hasSubtitle {
                    Image(systemName: "captions.bubble")
                        .font(.system(size: 8.5))
                        .foregroundStyle(.white)
                        .frame(width: 17, height: 17)
                        .background(Color.black.opacity(0.55))
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                }
            }
            Spacer(minLength: 0)
            HStack(alignment: .bottom, spacing: 4) {
                if work.rating > 0 {
                    HStack(spacing: 1) {
                        Image(systemName: "star.fill").font(.system(size: 7))
                        Text(String(format: "%.1f", work.rating))
                    }
                    .font(.system(size: 8.5, weight: .medium))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 4)
                    .frame(height: 15)
                    .background(Color.black.opacity(0.55))
                    .clipShape(RoundedRectangle(cornerRadius: 4))
                }
                if work.reviewCount > 0 {
                    HStack(spacing: 1) {
                        Image(systemName: "bubble.left.fill").font(.system(size: 6.5))
                        Text(Format.count(work.reviewCount))
                    }
                    .font(.system(size: 8.5, weight: .medium))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 4)
                    .frame(height: 15)
                    .background(Color.black.opacity(0.55))
                    .clipShape(RoundedRectangle(cornerRadius: 4))
                }
                Spacer(minLength: 0)
                if work.duration > 0 {
                    Text(Format.duration(Double(work.duration)))
                        .font(.system(size: 8.5, weight: .medium).monospacedDigit())
                        .foregroundStyle(.white)
                        .padding(.horizontal, 4)
                        .frame(height: 15)
                        .background(Color.black.opacity(0.55))
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                }
            }
        }
        .padding(5)
    }

    @ViewBuilder
    private var menu: some View {
        Button(model.t("播放")) { Task { await model.playWorkById(work.id) } }
        Button(model.t("作品详情")) { Task { await model.openDetail(work.id) } }
        Divider()
        Button(favorite ? model.t("查看 / 修改收藏") : model.t("收藏（标记 / 评论）")) {
            model.openFavorite(work)
        }
        Button(model.t("添加到列表")) {
            if model.requireAccount() { model.playlistTarget = work }
        }
        if let onRemoveFromPlaylist {
            Divider()
            Button(model.t("从列表移除"), role: .destructive) { onRemoveFromPlaylist(work) }
        }
    }
}

// MARK: - Compact album row

/// Horizontal album strip used inside the home page hero shelf.
struct AlbumShelf: View {
    @ObservedObject var model: AppModel
    @ObservedObject var player: PlayerController
    var works: [WorkSummary]

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: 14) {
                ForEach(works) { work in
                    AlbumCard(model: model, player: player, work: work)
                        .frame(width: 150)
                }
            }
            .padding(.vertical, 2)
        }
    }
}
