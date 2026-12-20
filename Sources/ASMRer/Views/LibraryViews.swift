import SwiftUI

// MARK: - Playlists

struct PlaylistsView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var player: PlayerController

    var body: some View {
        if let playlist = model.selectedPlaylist {
            playlistDetail(playlist)
        } else {
            listMode
        }
    }

    private var listMode: some View {
        VStack(alignment: .leading, spacing: 0) {
            PageHeader(title: model.t("我的列表")) {
                Button {
                    if model.requireAccount() {
                        model.playlistEditor = PlaylistEditorRequest(playlist: nil, workId: nil)
                    }
                } label: {
                    Label(model.t("新建"), systemImage: "plus")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }

            if model.user.isGuest {
                GuestBlock(model: model, text: "登录 asmr.one 账号后即可查看和管理列表。")
            } else if model.playlists.isEmpty {
                StateBlock(icon: "music.note.list", text: model.t("还没有列表。"),
                           hint: model.t("登录 asmr.one 账号后即可创建列表。"))
            } else {
                ScrollView {
                    LazyVStack(spacing: 4) {
                        ForEach(model.playlists) { playlist in
                            Button {
                                model.selectPlaylist(playlist)
                            } label: {
                                HStack(spacing: 8) {
                                    ZStack {
                                        RoundedRectangle(cornerRadius: 5)
                                            .fill(Theme.accentColor.opacity(0.14))
                                        Image(systemName: "list.bullet.rectangle")
                                            .font(.system(size: 15))
                                            .foregroundStyle(Theme.accentColor)
                                    }
                                    .frame(width: 30, height: 30)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(playlist.name)
                                            .font(.system(size: 11.5, weight: .semibold))
                                            .foregroundStyle(Theme.textPrimary)
                                            .lineLimit(1)
                                        Text("\(playlist.count) \(model.t("个作品")) · \(privacyLabel(playlist.privacy))")
                                            .font(.system(size: 9.5))
                                            .foregroundStyle(Theme.textMuted)
                                    }
                                    Spacer()
                                    if playlist.privacy == 0 {
                                        Image(systemName: "lock")
                                            .font(.system(size: 10))
                                            .foregroundStyle(Theme.textMuted)
                                    }
                                }
                                .padding(6)
                                .background(Theme.card)
                                .overlay(RoundedRectangle(cornerRadius: 5).stroke(Theme.border, lineWidth: 1))
                                .clipShape(RoundedRectangle(cornerRadius: 5))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.bottom, 8)
                }
            }
        }
    }

    private func privacyLabel(_ value: Int) -> String {
        switch value {
        case 1: model.t("不公开")
        case 2: model.t("公开")
        default: model.t("私密")
        }
    }

    private func playlistDetail(_ playlist: PlaylistSummary) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .bottom, spacing: 16) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [Theme.accentColor, Theme.accentColor.opacity(0.55)],
                                startPoint: .topLeading, endPoint: .bottomTrailing
                            )
                        )
                    Image(systemName: "music.note.list")
                        .font(.system(size: 36, weight: .semibold))
                        .foregroundStyle(.white)
                }
                .frame(width: 132, height: 132)
                .shadow(color: Theme.accentColor.opacity(0.25), radius: 14, y: 6)

                VStack(alignment: .leading, spacing: 5) {
                    Text(model.t("列表").uppercased())
                        .font(.system(size: 9.5, weight: .bold))
                        .tracking(1.4)
                        .foregroundStyle(Theme.textMuted)
                    Text(playlist.name)
                        .font(.system(size: 22, weight: .bold))
                        .tracking(-0.3)
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(2)
                    Text("\(playlist.count) \(model.t("个作品")) · \(privacyLabel(playlist.privacy))")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.textSecondary)
                    if !playlist.description.isEmpty {
                        Text(playlist.description)
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.textMuted)
                            .lineLimit(2)
                    }
                    HStack(spacing: 8) {
                        Button {
                            model.selectPlaylist(nil)
                        } label: {
                            Label(model.t("返回"), systemImage: "chevron.left")
                        }
                        .buttonStyle(.bordered)
                        .buttonBorderShape(.capsule)
                        .controlSize(.regular)

                        Button {
                            if model.requireAccount() {
                                model.playlistEditor = PlaylistEditorRequest(playlist: playlist, workId: nil)
                            }
                        } label: {
                            Label(model.t("编辑"), systemImage: "pencil")
                        }
                        .buttonStyle(.bordered)
                        .buttonBorderShape(.capsule)
                        .controlSize(.regular)
                        .tint(Theme.accentColor)

                        Button(role: .destructive) {
                            model.askDeletePlaylist(playlist)
                        } label: {
                            Label(model.t("删除"), systemImage: "trash")
                        }
                        .buttonStyle(.bordered)
                        .buttonBorderShape(.capsule)
                        .controlSize(.regular)
                    }
                    .padding(.top, 6)
                }
                Spacer(minLength: 0)
            }

            HStack(spacing: 10) {
                Text("#").frame(width: 18, alignment: .leading)
                Text(model.t("作品"))
                Spacer()
                Text(model.t("时长"))
            }
            .font(.system(size: 9, weight: .semibold))
            .foregroundStyle(Theme.textMuted)
            .padding(.horizontal, 8)
            .padding(.top, 18)
            .padding(.bottom, 5)
            .overlay(alignment: .bottom) {
                Rectangle().fill(Theme.hairline).frame(height: 1)
            }

            let state = model.playlistWorks
            if let error = state.error, state.works.isEmpty {
                StateBlock(
                    icon: "exclamationmark.triangle", text: error, error: true,
                    actionTitle: model.t("重试"),
                    action: { Task { await model.loadPlaylistWorks(reset: true) } }
                )
            } else if state.loading && state.works.isEmpty {
                SkeletonList()
            } else if state.works.isEmpty {
                StateBlock(icon: "music.note", text: model.t("这里还没有作品。"))
            } else {
                LazyVStack(spacing: 0) {
                    ForEach(Array(state.works.enumerated()), id: \.element.id) { index, work in
                        SearchResultRow(
                            model: model, work: work, index: index,
                            onRemove: {
                                Task { await model.removeFromPlaylist(playlist, workId: work.id) }
                            }
                        )
                        .onAppear {
                            if index == state.works.count - 1, state.hasMore {
                                Task { await model.loadPlaylistWorks() }
                            }
                        }
                    }
                }
                ListFooter(model: model, state: state, onLoadMore: {
                    Task { await model.loadPlaylistWorks() }
                })
            }
        }
    }
}
// MARK: - Local

struct LocalView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var player: PlayerController

    @State private var query = ""

    private var filtered: [LocalWork] {
        let text = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !text.isEmpty else { return model.localWorks }
        return model.localWorks.filter {
            $0.title.lowercased().contains(text) || $0.circleName.lowercased().contains(text)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PageHeader(
                title: model.t("本地"),
                subtitle: "\(model.localWorks.count) \(model.t("个作品"))"
            ) {
                if model.localLoading {
                    HStack(spacing: 4) {
                        LoadingSpinner(size: 10)
                        Text(model.t("扫描中…")).font(.system(size: 9.5)).foregroundStyle(Theme.textMuted)
                    }
                }
                IconButton(systemName: "arrow.clockwise", size: 12) {
                    Task { await model.loadLocal() }
                }
            }

            HStack(spacing: 4) {
                Image(systemName: "magnifyingglass").font(.system(size: 10)).foregroundStyle(Theme.textMuted)
                TextField(model.t("在本地作品中筛选…"), text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11))
                if !query.isEmpty {
                    IconButton(systemName: "xmark.circle.fill", size: 9) { query = "" }
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(Theme.field)
            .clipShape(RoundedRectangle(cornerRadius: 3))
            .padding(.bottom, 6)

            if filtered.isEmpty {
                StateBlock(
                    icon: "internaldrive",
                    text: query.isEmpty ? model.t("还没有下载到本地的作品。") : model.t("没有匹配的本地作品。"),
                    hint: query.isEmpty ? model.t("下载完成后会出现在这里,可直接播放。") : nil
                )
            } else {
                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(filtered) { work in
                            localCard(work)
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.bottom, 8)
                }
            }
        }
    }

    private func localCard(_ work: LocalWork) -> some View {
        HStack(spacing: 8) {
            ZStack {
                Rectangle().fill(Theme.field)
                if !work.coverUrl.isEmpty { RemoteImage(url: work.coverUrl) }
                else {
                    Image(systemName: "internaldrive")
                        .font(.system(size: 22)).foregroundStyle(Theme.textMuted)
                }
                Button {
                    model.playLocal(work)
                } label: {
                    ZStack {
                        Circle().fill(Color.black.opacity(0.55)).frame(width: 22, height: 22)
                        Image(systemName: "play.fill").font(.system(size: 9)).foregroundStyle(.white)
                    }
                }
                .buttonStyle(.plain)
            }
            .frame(width: 58, height: 58)
            .clipShape(RoundedRectangle(cornerRadius: 4))

            VStack(alignment: .leading, spacing: 2) {
                Text(Format.truncate(work.title, 48))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                Text("\(work.circleName.isEmpty ? model.t("未知社团") : work.circleName) · \(work.trackCount) \(model.t("音轨"))")
                    .font(.system(size: 9.5))
                    .foregroundStyle(Theme.textMuted)
                if let sourceId = work.sourceId, !sourceId.isEmpty {
                    SourceIdBadge(id: sourceId)
                }
                Text(
                    Size.format(work.bytes)
                        + (work.downloadedAt > 0
                            ? " · " + Format.date(
                                ISO8601DateFormatter().string(
                                    from: Date(timeIntervalSince1970: work.downloadedAt / 1000)
                                )
                            )
                            : "")
                )
                .font(.system(size: 9.5))
                .foregroundStyle(Theme.textMuted)
                HStack(spacing: 4) {
                    Button(model.t("播放")) { model.playLocal(work) }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.mini)
                    Button {
                        model.openDirectory(work.directory)
                    } label: {
                        Image(systemName: "folder")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    .help(model.t("打开目录"))
                    Button {
                        model.askDeleteLocal(work)
                    } label: {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    .help(model.t("删除本地文件"))
                }
            }
            Spacer(minLength: 0)
        }
        .padding(6)
        .background(Theme.card)
        .overlay(RoundedRectangle(cornerRadius: 5).stroke(Theme.border, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 5))
    }
}

// MARK: - Downloads

struct DownloadView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var downloads: DownloadManager

    private var tasks: [DownloadTask] { downloads.list() }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PageHeader(
                title: model.t("下载"),
                subtitle: "\(tasks.count) \(model.t("个任务"))"
            ) {
                if tasks.contains(where: { !["queued", "downloading", "paused"].contains($0.status.rawValue) }) {
                    Button(model.t("清除记录")) { downloads.clearFinished() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                }
            }

            if tasks.isEmpty {
                StateBlock(icon: "arrow.down.circle", text: model.t("还没有下载任务。"),
                           hint: model.t("在作品详情页点击「打包下载」。"))
            } else {
                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(tasks) { task in
                            DownloadCard(model: model, downloads: downloads, task: task)
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.bottom, 8)
                }
            }
        }
    }
}

struct DownloadCard: View {
    @ObservedObject var model: AppModel
    @ObservedObject var downloads: DownloadManager
    var task: DownloadTask

    private var progress: Double {
        if task.status == .completed { return 1 }
        if task.bytesTotal > 0 { return min(1, Double(task.bytesDone) / Double(task.bytesTotal)) }
        if task.filesTotal > 0 { return Double(task.filesDone) / Double(task.filesTotal) }
        return 0
    }

    private var statusColor: Color {
        switch task.status {
        case .downloading: Theme.accentColor
        case .completed: Theme.success
        case .failed: Theme.danger
        case .paused: Theme.warning
        default: Theme.textMuted
        }
    }

    private var statusText: String {
        switch task.status {
        case .queued: model.t("排队中")
        case .downloading: model.t("下载中")
        case .paused: model.t("已暂停")
        case .completed: model.t("已完成")
        case .cancelled: model.t("已取消")
        case .failed: model.t("失败")
        }
    }

    private var statusIcon: String {
        switch task.status {
        case .downloading: "arrow.down.circle"
        case .paused: "pause"
        case .completed: "checkmark.circle"
        case .failed: "xmark.octagon"
        case .cancelled: "nosign"
        default: "clock"
        }
    }

    private var active: Bool { ["queued", "downloading"].contains(task.status.rawValue) }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Text(Format.truncate(task.title, 60))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                Spacer()
                HStack(spacing: 2) {
                    Image(systemName: statusIcon).font(.system(size: 8))
                    Text(statusText)
                }
                .font(.system(size: 9.5))
                .foregroundStyle(statusColor)
            }
            ProgressBar(value: progress, height: 4)
            HStack(spacing: 6) {
                Text("\(task.filesDone)/\(task.filesTotal > 0 ? String(task.filesTotal) : "?") \(model.t("个文件"))")
                if task.bytesTotal > 0 {
                    Text("\(Size.format(task.bytesDone)) / \(Size.format(task.bytesTotal))")
                }
                if let error = task.error {
                    Text(Format.truncate(error, 30))
                        .foregroundStyle(Theme.danger)
                        .help(error)
                }
            }
            .font(.system(size: 9.5))
            .foregroundStyle(Theme.textMuted)
            HStack(spacing: 4) {
                switch task.status {
                case .paused:
                    Button(model.t("继续")) { downloads.resume(task.id) }
                        .buttonStyle(.bordered).controlSize(.mini)
                case .queued, .downloading:
                    Button(model.t("暂停")) { downloads.pause(task.id) }
                        .buttonStyle(.bordered).controlSize(.mini)
                case .completed:
                    Button(model.t("打开目录")) { model.openDirectory(task.folder) }
                        .buttonStyle(.bordered).controlSize(.mini)
                default:
                    EmptyView()
                }
                if active || task.status == .paused {
                    Button(model.t("取消")) { downloads.cancel(task.id) }
                        .buttonStyle(.bordered).controlSize(.mini)
                }
                Spacer()
            }
        }
        .padding(6)
        .background(Theme.card)
        .overlay(RoundedRectangle(cornerRadius: 5).stroke(Theme.border, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 5))
    }
}

// MARK: - Stats

struct StatsView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            PageHeader(title: model.t("统计")) {
                if model.stats.totalSeconds > 0 {
                    Button {
                        model.askResetStats()
                    } label: {
                        Label(model.t("重置"), systemImage: "arrow.counterclockwise")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }

            if model.statsLoading && model.stats.totalSeconds == 0 {
                HStack(spacing: 5) {
                    LoadingSpinner(size: 11)
                    Text(model.t("加载中…")).smallText().mutedText()
                }
            } else if model.stats.totalSeconds == 0 && model.stats.totalPlays == 0 {
                StateBlock(icon: "chart.bar", text: model.t("还没有收听记录。"),
                           hint: model.t("播放作品后会自动统计。"))
            } else {
                hero
                grid
                weekChart
                topWorks
                namedChips(title: "最常听的社团", entries: model.stats.topCircles)
                namedChips(title: "最常听的声优", entries: model.stats.topVas)
            }
        }
        .onAppear { Task { await model.loadStats() } }
    }

    private func timeText(_ seconds: Double) -> String {
        let total = Int(seconds)
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        if hours > 0 { return "\(hours) \(model.t("小时")) \(minutes) \(model.t("分"))" }
        if minutes > 0 { return "\(minutes) \(model.t("分钟"))" }
        return "\(total) \(model.t("秒"))"
    }

    private var hero: some View {
        VStack(spacing: 3) {
            Image(systemName: "clock").font(.system(size: 16)).foregroundStyle(Theme.accentColor)
            Text(timeText(model.stats.totalSeconds))
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(Theme.accentColor)
            Text(model.t("累计收听"))
                .font(.system(size: 10))
                .foregroundStyle(Theme.textMuted)
            Text("\(model.stats.totalPlays) \(model.t("次播放")) · \(model.stats.workCount) \(model.t("个作品")) · \(model.stats.trackCount) \(model.t("条音轨"))")
                .font(.system(size: 9.5))
                .foregroundStyle(Theme.textMuted)
        }
        .frame(maxWidth: .infinity)
        .padding(12)
        .background(
            LinearGradient(
                colors: [Theme.accentColor.opacity(0.14), .clear],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
        )
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Theme.border, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 6))
    }

    private var grid: some View {
        let cells: [(String, String, String)] = [
            ("flame", "\(model.stats.streak) \(model.t("天"))", model.t("连续天数")),
            ("calendar", "\(model.stats.activeDays) \(model.t("天"))", model.t("活跃天数")),
            ("clock.arrow.circlepath", averagePerDay, model.t("平均每天")),
            ("mic", "\(model.stats.vaCount)", model.t("声优")),
            ("person.2", "\(model.stats.circleCount)", model.t("社团")),
            ("heart", "\(model.stats.favoriteCount)", model.t("收藏")),
        ]
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 3), spacing: 4) {
            ForEach(Array(cells.enumerated()), id: \.offset) { _, cell in
                VStack(spacing: 2) {
                    Image(systemName: cell.0).font(.system(size: 11)).foregroundStyle(Theme.accentColor)
                    Text(cell.1).font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.textPrimary)
                    Text(cell.2).font(.system(size: 9)).foregroundStyle(Theme.textMuted)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
                .background(Theme.card)
                .overlay(RoundedRectangle(cornerRadius: 5).stroke(Theme.border, lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: 5))
            }
        }
    }

    private var averagePerDay: String {
        guard model.stats.activeDays > 0 else { return timeText(0) }
        return timeText(model.stats.totalSeconds / Double(model.stats.activeDays))
    }

    private var weekChart: some View {
        let days = Array(model.stats.days.suffix(7))
        let maxSeconds = max(days.map(\.seconds).max() ?? 1, 1)
        return VStack(alignment: .leading, spacing: 3) {
            SectionLabel(text: model.t("最近 7 天"))
            HStack(alignment: .bottom, spacing: 4) {
                ForEach(days, id: \.day) { day in
                    VStack(spacing: 2) {
                        ZStack(alignment: .bottom) {
                            RoundedRectangle(cornerRadius: 3)
                                .fill(Color.gray.opacity(0.1))
                            RoundedRectangle(cornerRadius: 3)
                                .fill(Theme.accentColor.opacity(0.75))
                                .frame(height: max(4, CGFloat(day.seconds / maxSeconds) * 60))
                        }
                        .frame(height: 60)
                        Text(String(day.day.suffix(5)))
                            .font(.system(size: 8))
                            .foregroundStyle(Theme.textMuted)
                    }
                    .frame(maxWidth: .infinity)
                    .help("\(day.day) · \(timeText(day.seconds))")
                }
            }
        }
        .padding(6)
        .background(Theme.card)
        .overlay(RoundedRectangle(cornerRadius: 5).stroke(Theme.border, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 5))
    }

    private var topWorks: some View {
        VStack(alignment: .leading, spacing: 3) {
            SectionLabel(text: model.t("最常听的作品"))
            if model.stats.topWorks.isEmpty {
                Text(model.t("这里还没有作品。")).font(.system(size: 10)).foregroundStyle(Theme.textMuted)
            } else {
                ForEach(Array(model.stats.topWorks.enumerated()), id: \.offset) { index, entry in
                    HStack(spacing: 5) {
                        Text("\(index + 1)")
                            .font(.system(size: 9))
                            .foregroundStyle(Theme.textMuted)
                            .frame(width: 12)
                        ZStack {
                            Rectangle().fill(Theme.field)
                            if !entry.coverUrl.isEmpty { RemoteImage(url: entry.coverUrl) }
                        }
                        .frame(width: 26, height: 26)
                        .clipShape(RoundedRectangle(cornerRadius: 3))
                        VStack(alignment: .leading, spacing: 1) {
                            Text(entry.title)
                                .font(.system(size: 10.5))
                                .foregroundStyle(Theme.textPrimary)
                                .lineLimit(1)
                            Text(entry.circle.isEmpty ? model.t("未知社团") : entry.circle)
                                .font(.system(size: 9))
                                .foregroundStyle(Theme.textMuted)
                                .lineLimit(1)
                        }
                        Spacer()
                        Text(timeText(entry.seconds))
                            .font(.system(size: 9).monospacedDigit())
                            .foregroundStyle(Theme.textMuted)
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { Task { await model.openDetail(entry.workId) } }
                }
            }
        }
    }

    private func namedChips(title: String, entries: [StatsNamedEntry]) -> some View {
        Group {
            if !entries.isEmpty {
                VStack(alignment: .leading, spacing: 3) {
                    SectionLabel(text: model.t(title))
                    FlowLayout(spacing: 3) {
                        ForEach(Array(entries.enumerated()), id: \.offset) { index, entry in
                            HStack(spacing: 3) {
                                Text("\(index + 1)")
                                    .font(.system(size: 8.5))
                                    .foregroundStyle(Theme.accentColor)
                                Text(Format.truncate(entry.name, 24))
                                    .font(.system(size: 9.5))
                                    .foregroundStyle(Theme.textSecondary)
                                Text(timeText(entry.seconds))
                                    .font(.system(size: 8.5))
                                    .foregroundStyle(Theme.textMuted)
                            }
                            .padding(.horizontal, 4)
                            .frame(height: 17)
                            .background(Color.gray.opacity(0.12))
                            .clipShape(RoundedRectangle(cornerRadius: 3))
                        }
                    }
                }
            }
        }
    }
}
