import SwiftUI

// MARK: - Sidebar

/// Left navigation rail matching the design: brand, primary sections and
/// the user's playlists.
struct SidebarView: View {
    @ObservedObject var model: AppModel

    private let primary: [Tab] = [.recommend, .latest, .popular, .random, .history, .favorites]
    private let more: [Tab] = [.local, .downloads, .stats]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            brand
                .padding(.horizontal, 10)
                .padding(.bottom, 18)

            ForEach(primary) { tab in
                row(tab)
            }

            playlists

            sectionLabel("更多")
            ForEach(more) { tab in
                row(tab)
            }

            Spacer(minLength: 8)
        }
        .padding(.horizontal, 10)
        .padding(.top, 16)
        .padding(.bottom, 10)
        .frame(width: 224)
        .background(Theme.sidebar)
    }

    private var brand: some View {
        HStack(spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Theme.accentColor, Theme.accentColor.opacity(0.6)],
                            startPoint: .topLeading, endPoint: .bottomTrailing
                        )
                    )
                Image(systemName: "waveform")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.white)
            }
            .frame(width: 26, height: 26)

            Text("ASMRer")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(Theme.textPrimary)
            Spacer(minLength: 0)
        }
    }

    private func sectionLabel(_ text: String) -> some View {
        Text(model.t(text))
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(Theme.textMuted)
            .padding(.horizontal, 8)
            .padding(.top, 14)
            .padding(.bottom, 3)
    }

    private func row(_ tab: Tab) -> some View {
        SidebarRow(
            icon: icon(for: tab),
            title: model.t(tab.label),
            count: badge(for: tab),
            active: model.tab == tab && model.detail == nil
        ) {
            model.selectTab(tab)
        }
    }

    private func icon(for tab: Tab) -> String {
        switch tab {
        case .recommend: "house"
        case .latest: "sparkles"
        case .popular: "chart.bar.xaxis"
        case .search: "magnifyingglass"
        case .favorites: "heart"
        case .playlists: "music.note.list"
        case .random: "dot.radiowaves.left.and.right"
        case .history: "clock"
        case .local: "internaldrive"
        case .downloads: "arrow.down.circle"
        case .stats: "chart.bar"
        }
    }

    private func badge(for tab: Tab) -> Int? {
        switch tab {
        case .favorites: return model.favoriteCount > 0 ? model.favoriteCount : nil
        case .history: return model.historyEntries.isEmpty ? nil : model.historyEntries.count
        case .downloads:
            let active = model.downloads.tasks.filter {
                ["queued", "downloading", "paused"].contains($0.status.rawValue)
            }.count
            return active > 0 ? active : nil
        default: return nil
        }
    }

    private var playlists: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Text(model.t("我的列表"))
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Theme.textMuted)
                Spacer(minLength: 0)
                Button {
                    if model.requireAccount() {
                        model.playlistEditor = PlaylistEditorRequest(playlist: nil, workId: nil)
                    }
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(Theme.textMuted)
                        .frame(width: 16, height: 16)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(model.t("新建"))
            }
            .padding(.horizontal, 8)
            .padding(.top, 14)
            .padding(.bottom, 3)

            if model.playlists.isEmpty {
                Text(model.t("还没有列表。"))
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.textMuted.opacity(0.8))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
            } else {
                ForEach(model.playlists.prefix(6)) { playlist in
                    SidebarRow(
                        icon: "music.note",
                        title: playlist.name,
                        count: nil,
                        active: model.tab == .playlists && model.selectedPlaylist?.id == playlist.id
                    ) {
                        model.selectTab(.playlists)
                        model.selectPlaylist(playlist)
                    }
                }
            }
        }
    }
}

struct SidebarRow: View {
    var icon: String
    var title: String
    var count: Int?
    var active: Bool
    var action: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: icon)
                    .font(.system(size: 12.5, weight: .medium))
                    .frame(width: 18)
                Text(title)
                    .font(.system(size: 12.5, weight: active ? .semibold : .regular))
                    .lineLimit(1)
                Spacer(minLength: 0)
                if let count, count > 0 {
                    Text("\(count)")
                        .font(.system(size: 9.5))
                        .monospacedDigit()
                        .opacity(0.65)
                }
            }
            .foregroundStyle(active ? Theme.accentColor : Theme.textSecondary)
            .padding(.horizontal, 8)
            .frame(height: 30)
            .background(active ? Theme.selectionFill : hovering ? Theme.rowHover : .clear)
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(title)
    }
}

// MARK: - Content top bar

struct ContentTopBar: View {
    @ObservedObject var model: AppModel

    private var detailTitle: String? { model.detail?.work.title }

    var body: some View {
        HStack(spacing: 8) {
            if model.detail != nil {
                Button {
                    model.closeDetail()
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.textSecondary)
                        .frame(width: 26, height: 26)
                        .background(Theme.tile)
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
                .help(model.t("返回"))
                Text(detailTitle ?? "")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                    .frame(maxWidth: 220)
            }

            Spacer(minLength: 8)

            searchField

            Spacer(minLength: 8)

            accountButton
            IconButton(
                systemName: "list.bullet", size: 13, active: model.queueOpen,
                tooltip: model.t("播放队列"), badge: model.player.queue.count
            ) {
                model.queueOpen.toggle()
            }
            IconButton(systemName: "gearshape", size: 13, tooltip: model.t("设置")) {
                model.settingsOpen = true
            }
        }
        .padding(.horizontal, 16)
        .frame(height: 52)
        .background(Theme.canvas)
    }

    private var accountButton: some View {
        Button {
            model.loginOpen = true
        } label: {
            ZStack {
                Circle().fill(
                    model.user.isGuest ? Theme.accentColor.opacity(0.14) : Theme.tile
                )
                Image(systemName: model.user.isGuest ? "person" : "person.crop.circle.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(model.user.isGuest ? Theme.accentColor : Theme.textSecondary)
            }
            .frame(width: 24, height: 24)
        }
        .buttonStyle(.plain)
        .help(model.user.isGuest ? model.t("访客账号，点击登录") : model.t("已登录：\(model.user.name)"))
    }

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 10))
                .foregroundStyle(Theme.textMuted)
            TextField(model.t("搜索音乐、社团、声优或标签…"), text: Binding(
                get: { model.searchDraft.keyword },
                set: { model.searchDraft.keyword = $0 }
            ))
            .textFieldStyle(.plain)
            .font(.system(size: 12))
            .onSubmit {
                model.selectTab(.search)
                Task { await model.submitSearch() }
            }
            if !model.searchDraft.keyword.isEmpty {
                IconButton(systemName: "xmark.circle.fill", size: 9) {
                    model.searchDraft.keyword = ""
                }
            }
        }
        .padding(.horizontal, 10)
        .frame(maxWidth: 520)
        .frame(height: 30)
        .background(Theme.tile)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

// MARK: - Page header

/// Large page title with an optional trailing control.
struct PageHeader<Trailing: View>: View {
    var title: String
    var subtitle: String?
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(alignment: .bottom, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 24, weight: .bold))
                    .tracking(-0.4)
                    .foregroundStyle(Theme.textPrimary)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.textMuted)
                }
            }
            Spacer(minLength: 0)
            trailing()
        }
        .padding(.bottom, 12)
    }
}

extension PageHeader where Trailing == EmptyView {
    init(title: String, subtitle: String? = nil) {
        self.init(title: title, subtitle: subtitle) { EmptyView() }
    }
}

/// Small section heading used between shelves and grids.
struct SectionHeading: View {
    var title: String
    var action: String? = nil
    var onAction: (() -> Void)? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title)
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(Theme.textPrimary)
            Spacer(minLength: 0)
            if let action, let onAction {
                Button(action, action: onAction)
                    .buttonStyle(.plain)
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.textMuted)
            }
        }
        .padding(.top, 16)
        .padding(.bottom, 8)
    }
}
