import SwiftUI

// MARK: - Player bar

struct PlayerBar: View {
    @ObservedObject var model: AppModel
    @ObservedObject var player: PlayerController

    @State private var sleepOpen = false
    @State private var dragging = false
    @State private var dragValue: Double = 0

    private var state: PlayerState { player.state }
    private var current: QueueItem? { state.current }

    private var overallProgress: Double {
        let items = player.queue
        guard !items.isEmpty, player.queueIndex >= 0 else { return 0 }
        let total = items.reduce(0) { $0 + max($1.duration, 1) }
        guard total > 0 else { return 0 }
        let before = items.prefix(player.queueIndex).reduce(0) { $0 + max($1.duration, 1) }
        let currentDuration = max(items[player.queueIndex].duration, 1)
        return min(1, (before + min(state.position, currentDuration)) / total)
    }

    var body: some View {
        VStack(spacing: 3) {
            topRow
            progressRow
            controlsRow
        }
        .padding(.horizontal, 10)
        .padding(.top, 7)
        .padding(.bottom, 5)
        .background(Theme.background.opacity(0.92))
        .overlay(alignment: .top) {
            Rectangle()
                .fill(state.error == nil ? Theme.border : Theme.accentColor.opacity(0.5))
                .frame(height: 1)
        }
        .overlay(alignment: .bottom) {
            if let error = state.error {
                Text(error)
                    .font(.system(size: 10))
                    .foregroundStyle(Color(hex: "#ff9b9b"))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Theme.accentColor.opacity(0.16))
                    .clipShape(RoundedRectangle(cornerRadius: 4))
                    .padding(.bottom, 78)
                    .allowsHitTesting(false)
            }
        }
    }

    // MARK: Top

    private var topRow: some View {
        HStack(spacing: 7) {
            Button {
                if let current { Task { await model.openDetail(current.workId) } }
            } label: {
                ZStack {
                    Rectangle().fill(Theme.field)
                    if let current, !current.coverUrl.isEmpty { RemoteImage(url: current.coverUrl) }
                }
                .frame(width: 36, height: 36)
                .clipShape(RoundedRectangle(cornerRadius: 5))
            }
            .buttonStyle(.plain)
            .help(model.t("查看作品"))

            VStack(alignment: .leading, spacing: 1) {
                Text(Format.truncate(current?.trackTitle ?? "", 64))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                Text(Format.truncate(current?.workTitle ?? "", 64))
                    .font(.system(size: 9.5))
                    .foregroundStyle(Theme.textMuted)
                    .lineLimit(1)
                if !model.subtitleOpen, let text = currentSubtitleText {
                    Button {
                        model.subtitleOpen = true
                    } label: {
                        Text(Format.truncate(text, 80))
                            .font(.system(size: 9.5))
                            .foregroundStyle(Theme.accentColor)
                            .lineLimit(1)
                    }
                    .buttonStyle(.plain)
                    .help(model.t("展开字幕"))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            IconButton(
                systemName: "captions.bubble", size: 13, active: model.subtitleOpen,
                disabled: current?.subtitle == nil,
                tooltip: current?.subtitle == nil
                    ? model.t("当前音轨没有字幕")
                    : model.subtitleOpen ? model.t("关闭字幕") : model.t("显示字幕")
            ) {
                model.toggleSubtitlePanel()
            }
            IconButton(
                systemName: model.isFavorite(current?.workId ?? 0) ? "heart.fill" : "heart",
                size: 13,
                active: model.isFavorite(current?.workId ?? 0),
                tooltip: model.isFavorite(current?.workId ?? 0)
                    ? model.t("取消收藏当前作品") : model.t("收藏当前作品")
            ) {
                model.openFavoriteForCurrent()
            }
            IconButton(
                systemName: "list.bullet", size: 14, active: model.queueOpen,
                tooltip: model.t("播放队列"), badge: player.queue.count
            ) {
                model.queueOpen.toggle()
            }
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 2)
        .background(
            LinearGradient(
                stops: [
                    .init(color: Theme.accentColor.opacity(0.14 * overallProgress + 0.03), location: 0),
                    .init(color: Theme.accentColor.opacity(0.03), location: overallProgress),
                    .init(color: .clear, location: overallProgress),
                ],
                startPoint: .leading, endPoint: .trailing
            )
        )
        .clipShape(RoundedRectangle(cornerRadius: 4))
    }

    private var currentSubtitleText: String? {
        guard let index = model.activeCueIndex(), model.subtitle.cues.indices.contains(index) else {
            return nil
        }
        return model.subtitle.cues[index].text
    }

    // MARK: Progress

    private var progressRow: some View {
        HStack(spacing: 5) {
            Text(Format.duration(dragging ? dragValue : state.position))
                .frame(minWidth: 32)
            TrackSlider(
                value: dragging ? dragValue : state.position,
                range: 0...max(state.duration, 0.01),
                enabled: state.duration > 0,
                onChanged: { value in
                    dragging = true
                    dragValue = value
                },
                onCommit: { value in
                    dragging = false
                    player.seek(value)
                }
            )
            Text(Format.duration(state.duration))
                .frame(minWidth: 32)
        }
        .font(.system(size: 9).monospacedDigit())
        .foregroundStyle(Theme.textMuted)
    }

    // MARK: Controls

    private var controlsRow: some View {
        HStack(spacing: 2) {
            HStack(spacing: 1) {
                IconButton(
                    systemName: state.repeatMode == .one ? "repeat.1" : "repeat",
                    size: 12, active: state.repeatMode != .off,
                    tooltip: model.t(
                        state.repeatMode == .off ? "循环：关闭"
                            : state.repeatMode == .all ? "循环：列表" : "循环：单曲"
                    )
                ) { player.cycleRepeat() }
                IconButton(
                    systemName: "shuffle", size: 12, active: state.shuffle,
                    tooltip: model.t(state.shuffle ? "随机播放：开启" : "随机播放：关闭")
                ) { player.toggleShuffle() }
                ZStack(alignment: .topTrailing) {
                    IconButton(
                        systemName: "timer", size: 12, active: model.sleepDeadline != nil,
                        tooltip: model.t("定时停止")
                    ) { sleepOpen.toggle() }
                    if model.sleepDeadline != nil {
                        TimelineView(.periodic(from: .now, by: 1)) { context in
                            Text(remainingText(from: context.date))
                                .font(.system(size: 8, design: .monospaced))
                                .foregroundStyle(Theme.accentColor)
                                .offset(x: 8, y: 8)
                        }
                    }
                }
                .popover(isPresented: $sleepOpen, arrowEdge: .bottom) {
                    SleepMenu(model: model) { sleepOpen = false }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 3) {
                IconButton(systemName: "backward.fill", size: 15, tooltip: model.t("上一首")) {
                    player.previous()
                }
                Button {
                    player.toggle()
                } label: {
                    ZStack {
                        Circle().fill(Theme.accentColor).frame(width: 28, height: 28)
                        if state.loading {
                            LoadingSpinner(size: 13).foregroundStyle(.white)
                        } else {
                            Image(systemName: state.playing ? "pause.fill" : "play.fill")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(.white)
                        }
                    }
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 2)
                .help(state.playing ? model.t("暂停") : model.t("播放"))
                IconButton(systemName: "forward.fill", size: 15, tooltip: model.t("下一首")) {
                    player.next()
                }
            }

            HStack(spacing: 4) {
                Button {
                    model.cycleSpeed()
                } label: {
                    Text(String(format: "%.2fx", state.speed))
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(Theme.textSecondary)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .overlay(RoundedRectangle(cornerRadius: 3).stroke(Theme.border, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .help(model.t("切换播放速度"))

                IconButton(
                    systemName: state.volume == 0 ? "speaker.slash" : "speaker.wave.2",
                    size: 12, tooltip: state.volume == 0 ? model.t("取消静音") : model.t("静音")
                ) { model.toggleMute() }

                VolumeSlider(value: state.volume) { value in
                    model.setVolume(value)
                }
                .frame(width: 46)
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }

    private func remainingText(from date: Date) -> String {
        guard let deadline = model.sleepDeadline else { return "" }
        let seconds = max(0, deadline.timeIntervalSince(date))
        let days = Int(seconds / 86400)
        let hours = Int(seconds.truncatingRemainder(dividingBy: 86400) / 3600)
        let minutes = Int(seconds.truncatingRemainder(dividingBy: 3600) / 60)
        let secs = Int(seconds.truncatingRemainder(dividingBy: 60))
        if days > 0 { return "\(days)d" }
        if hours > 0 { return String(format: "%d:%02d", hours, minutes) }
        return String(format: "%d:%02d", minutes, secs)
    }
}

// MARK: - Sliders

struct TrackSlider: View {
    var value: Double
    var range: ClosedRange<Double>
    var enabled: Bool
    var onChanged: (Double) -> Void
    var onCommit: (Double) -> Void

    @State private var preview: Double = 0
    @State private var dragging = false

    var body: some View {
        GeometryReader { geometry in
            let width = max(geometry.size.width, 1)
            let fraction = min(1, max(0, (dragging ? preview : value) / range.upperBound))
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.field).frame(height: 3)
                Capsule().fill(Theme.accentColor).frame(width: fraction * width, height: 3)
                Circle()
                    .fill(Theme.accentColor)
                    .frame(width: 9, height: 9)
                    .overlay(Circle().stroke(Theme.background, lineWidth: 2))
                    .offset(x: fraction * width - 4.5)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        guard enabled else { return }
                        dragging = true
                        preview = min(max(0, Double(gesture.location.x / width)), 1) * range.upperBound
                        onChanged(preview)
                    }
                    .onEnded { _ in
                        guard enabled else { return }
                        dragging = false
                        onCommit(preview)
                    }
            )
        }
        .frame(height: 14)
        .opacity(enabled ? 1 : 0.4)
    }
}

struct VolumeSlider: View {
    var value: Double
    var onChange: (Double) -> Void

    var body: some View {
        GeometryReader { geometry in
            let width = max(geometry.size.width, 1)
            let fraction = min(1, max(0, value / 100))
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.field).frame(height: 3)
                Capsule().fill(Theme.textSecondary).frame(width: fraction * width, height: 3)
                Circle().fill(Theme.textSecondary).frame(width: 7, height: 7)
                    .offset(x: fraction * width - 3.5)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        onChange(min(100, max(0, Double(gesture.location.x / width) * 100)))
                    }
            )
        }
        .frame(height: 12)
        .help("音量 \(Int(value))%")
    }
}

// MARK: - Sleep menu

struct SleepMenu: View {
    @ObservedObject var model: AppModel
    var dismiss: () -> Void

    @State private var customValue = ""
    @State private var unitIndex = 1

    private let units: [(String, Double)] = [
        ("秒", 1), ("分", 60), ("时", 3600), ("天", 86400),
        ("月", 2_592_000), ("年", 31_536_000),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(model.t("定时停止"))
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundStyle(Theme.textMuted)
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
            ForEach([15, 30, 45, 60, 90, 120], id: \.self) { minutes in
                Button {
                    model.setSleepTimer(seconds: Double(minutes) * 60, label: "\(minutes) 分钟")
                    dismiss()
                } label: {
                    Text("\(minutes) \(model.t("分"))")
                        .font(.system(size: 11))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            HStack(spacing: 4) {
                TextField(model.t("自定义"), text: $customValue)
                    .textFieldStyle(.roundedBorder)
                    .controlSize(.mini)
                    .frame(width: 56)
                    .onSubmit { confirmCustom() }
                Picker("", selection: $unitIndex) {
                    ForEach(units.indices, id: \.self) { index in
                        Text(model.t(units[index].0)).tag(index)
                    }
                }
                .labelsHidden()
                .controlSize(.mini)
                .frame(width: 60)
                Button(model.t("确定")) { confirmCustom() }
                    .controlSize(.mini)
                    .disabled(Double(customValue) == nil)
            }
            .padding(4)
            if model.sleepDeadline != nil {
                Button {
                    model.cancelSleepTimer()
                    dismiss()
                } label: {
                    Text(model.t("关闭定时"))
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.danger)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .frame(minWidth: 160)
    }

    private func confirmCustom() {
        guard let number = Double(customValue), number > 0 else { return }
        let seconds = number * units[unitIndex].1
        model.setSleepTimer(seconds: seconds, label: "\(customValue) \(units[unitIndex].0)")
        dismiss()
    }
}

// MARK: - Queue panel

struct QueuePanel: View {
    @ObservedObject var model: AppModel
    @ObservedObject var player: PlayerController

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Text(model.t("播放队列"))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                Text("\(player.queue.count)")
                    .font(.system(size: 9))
                    .foregroundStyle(Theme.textMuted)
                Spacer()
                if !player.queue.isEmpty {
                    IconButton(systemName: "trash", size: 12, tooltip: model.t("清空队列")) {
                        player.clearQueue()
                    }
                }
                IconButton(systemName: "xmark", size: 12, tooltip: model.t("关闭")) {
                    model.queueOpen = false
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .overlay(alignment: .bottom) { Rectangle().fill(Theme.border).frame(height: 1) }

            ScrollView {
                if player.queue.isEmpty {
                    StateBlock(icon: "list.bullet", text: model.t("播放队列是空的。"),
                               hint: model.t("在作品上点击播放即可加入。"))
                } else {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(player.queue.enumerated()), id: \.element.key) { index, item in
                            QueueRow(model: model, player: player, item: item, index: index)
                        }
                    }
                }
            }
        }
        .frame(maxHeight: 280)
        .background(Theme.backgroundSecondary)
        .overlay(alignment: .top) { Rectangle().fill(Theme.border).frame(height: 1) }
    }
}

struct QueueRow: View {
    @ObservedObject var model: AppModel
    @ObservedObject var player: PlayerController
    var item: QueueItem
    var index: Int

    @State private var hovering = false
    private var current: Bool { index == player.queueIndex }

    var body: some View {
        HStack(spacing: 7) {
            Group {
                if current {
                    Image(systemName: "play.fill").font(.system(size: 9))
                } else {
                    Text("\(index + 1)").font(.system(size: 9))
                }
            }
            .foregroundStyle(current ? Theme.accentColor : Theme.textMuted)
            .frame(width: 15)

            VStack(alignment: .leading, spacing: 1) {
                Text(Format.truncate(item.trackTitle, 60))
                    .font(.system(size: 10.5))
                    .foregroundStyle(current ? Theme.accentColor : Theme.textPrimary)
                    .lineLimit(1)
                HStack(spacing: 4) {
                    Text(Format.truncate(item.workTitle, 60))
                        .font(.system(size: 9))
                        .foregroundStyle(Theme.textMuted)
                        .lineLimit(1)
                    if !item.sourceId.isEmpty { SourceIdBadge(id: item.sourceId) }
                }
            }
            Spacer(minLength: 0)
            Text(Format.duration(item.duration))
                .font(.system(size: 9).monospacedDigit())
                .foregroundStyle(Theme.textMuted)
            IconButton(systemName: "xmark", size: 9, tooltip: model.t("从队列移除")) {
                player.removeFromQueue(index)
            }
            .opacity(hovering ? 0.7 : 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(current ? Theme.accentColor.opacity(0.14) : hovering ? Theme.cardHover : .clear)
        .overlay(alignment: .bottom) { Rectangle().fill(Color.gray.opacity(0.08)).frame(height: 1) }
        .contentShape(Rectangle())
        .onTapGesture { player.jump(to: index) }
        .onHover { hovering = $0 }
    }
}

// MARK: - Subtitle panel

struct SubtitlePanel: View {
    @ObservedObject var model: AppModel
    @ObservedObject var player: PlayerController

    @State private var showAppearance = false
    @State private var lastActive: Int?

    private var active: Int? { model.activeCueIndex() }
    private var waiting: Int? { model.waitingCueIndex() }

    private var highlight: Color {
        model.settings.subtitleHighlightColor.isEmpty
            ? Theme.accentColor
            : Color(hex: model.settings.subtitleHighlightColor)
    }

    private var backgroundOpacity: Double {
        model.settings.subtitleBackgroundSync
            ? model.settings.backgroundOpacity
            : model.settings.subtitleBackgroundOpacity
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            if showAppearance { appearance }
            timeline
            if !model.subtitle.sourceTitle.isEmpty {
                Text(model.subtitle.sourceTitle)
                    .font(.system(size: 8.5))
                    .foregroundStyle(Theme.textMuted)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 10)
                    .padding(.bottom, 4)
            }
        }
        .frame(maxHeight: 280)
        .background(Theme.background.opacity(max(0.05, backgroundOpacity / 100)))
        .overlay(alignment: .top) { Rectangle().fill(Theme.border).frame(height: 1) }
    }

    private var header: some View {
        HStack(spacing: 6) {
            Image(systemName: "captions.bubble").font(.system(size: 11))
            Text(model.t("字幕")).font(.system(size: 10.5, weight: .semibold))
            if !model.subtitle.cues.isEmpty {
                Text("\(model.subtitle.cues.count) \(model.t("句"))")
                    .font(.system(size: 9))
                    .foregroundStyle(Theme.textMuted)
            }
            Spacer()
            IconButton(systemName: "paintpalette", size: 11, active: showAppearance,
                       tooltip: model.t("字幕外观")) { showAppearance.toggle() }
            IconButton(systemName: "arrow.clockwise", size: 11, tooltip: model.t("强制刷新字幕")) {
                Task { await model.refreshSubtitle() }
            }
            IconButton(systemName: "xmark", size: 12, tooltip: model.t("关闭字幕")) {
                model.subtitleOpen = false
            }
        }
        .foregroundStyle(Theme.textSecondary)
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.border).frame(height: 1) }
    }

    private var appearance: some View {
        VStack(spacing: 4) {
            HStack(spacing: 6) {
                FieldLabel(text: model.t("颜色"))
                HexColorField(value: model.binding(\.subtitleColor))
                FieldLabel(text: model.t("高亮"))
                HexColorField(value: model.binding(\.subtitleHighlightColor), placeholder: "跟随主题")
                Spacer()
            }
            HStack(spacing: 6) {
                FieldLabel(text: model.t("大小"))
                Slider(value: model.binding(\.subtitleFontSize), in: 8...24)
                    .controlSize(.mini)
                Text("\(Int(model.settings.subtitleFontSize))px")
                    .font(.system(size: 9).monospacedDigit())
                    .frame(width: 36, alignment: .trailing)
                    .foregroundStyle(Theme.textMuted)
            }
            HStack(spacing: 6) {
                FieldLabel(text: model.t("文字"))
                Slider(value: model.binding(\.subtitleTextOpacity), in: 0...100)
                    .controlSize(.mini)
                Text("\(Int(model.settings.subtitleTextOpacity))%")
                    .font(.system(size: 9).monospacedDigit())
                    .frame(width: 36, alignment: .trailing)
                    .foregroundStyle(Theme.textMuted)
            }
            HStack(spacing: 6) {
                FieldLabel(text: model.t("背景"))
                Slider(
                    value: model.binding(\.subtitleBackgroundOpacity), in: 0...100
                )
                .controlSize(.mini)
                .disabled(model.settings.subtitleBackgroundSync)
                Text("\(Int(backgroundOpacity))%")
                    .font(.system(size: 9).monospacedDigit())
                    .frame(width: 36, alignment: .trailing)
                    .foregroundStyle(Theme.textMuted)
                Toggle(model.t("同步全局"), isOn: model.binding(\.subtitleBackgroundSync))
                    .toggleStyle(.checkbox)
                    .font(.system(size: 9.5))
            }
            HStack {
                Text(model.t("仅影响字幕弹窗，不影响状态栏字幕。"))
                    .font(.system(size: 8.5))
                    .foregroundStyle(Theme.textMuted.opacity(0.8))
                Spacer()
                Button(model.t("恢复默认")) {
                    model.updateSetting(\.subtitleColor, "#e0e0e0")
                    model.updateSetting(\.subtitleHighlightColor, "")
                    model.updateSetting(\.subtitleFontSize, 11)
                    model.updateSetting(\.subtitleTextOpacity, 100)
                    model.updateSetting(\.subtitleBackgroundOpacity, 100)
                    model.updateSetting(\.subtitleBackgroundSync, false)
                }
                .controlSize(.mini)
            }
        }
        .font(.system(size: 9.5))
        .foregroundStyle(Theme.textMuted)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.border).frame(height: 1) }
    }

    private var timeline: some View {
        ScrollViewReader { proxy in
            ScrollView {
                if model.subtitle.loading {
                    HStack(spacing: 5) {
                        LoadingSpinner(size: 12)
                        Text(model.t("正在载入字幕…")).smallText().mutedText()
                    }
                    .frame(maxWidth: .infinity)
                    .padding(16)
                } else if let error = model.subtitle.error {
                    FormError(text: error).padding(10)
                } else if model.subtitle.cues.isEmpty {
                    Text(model.t("这条音轨没有可用的字幕。"))
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.textMuted)
                        .frame(maxWidth: .infinity)
                        .padding(16)
                } else {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(model.subtitle.cues) { cue in
                            let isActive = cue.id == active
                            let isWaiting = cue.id == waiting
                            Button {
                                model.seekToCue(cue)
                            } label: {
                                HStack(alignment: .firstTextBaseline, spacing: 7) {
                                    Text(Format.duration(cue.start))
                                        .font(.system(size: 9).monospacedDigit())
                                        .foregroundStyle(Theme.textMuted)
                                        .frame(width: 34, alignment: .leading)
                                    Text(cue.text)
                                        .font(.system(
                                            size: isActive
                                                ? model.settings.subtitleFontSize * 1.2
                                                : model.settings.subtitleFontSize,
                                            weight: isActive ? .semibold : .regular
                                        ))
                                        .foregroundStyle(
                                            isActive
                                                ? highlight.opacity(model.settings.subtitleTextOpacity / 100)
                                                : Theme.textSecondary.opacity(model.settings.subtitleTextOpacity / 100)
                                        )
                                        .multilineTextAlignment(.leading)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                    if isWaiting {
                                        Image(systemName: "sparkle")
                                            .font(.system(size: 9))
                                            .foregroundStyle(Theme.accentColor)
                                    }
                                }
                                .padding(.horizontal, 6)
                                .padding(.vertical, 4)
                                .background(isActive ? Theme.accentColor.opacity(0.14) : .clear)
                                .clipShape(RoundedRectangle(cornerRadius: 4))
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .id(cue.id)
                            .help(model.t("跳转到 \(Format.duration(cue.start))"))
                        }
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 4)
                }
            }
            .onChange(of: active) { _, newValue in
                guard newValue != lastActive else { return }
                lastActive = newValue
                if let target = newValue ?? waiting {
                    withAnimation(.easeInOut(duration: 0.25)) {
                        proxy.scrollTo(target, anchor: .center)
                    }
                }
            }
            .onChange(of: waiting) { _, newValue in
                if active == nil, let newValue {
                    withAnimation(.easeInOut(duration: 0.25)) {
                        proxy.scrollTo(newValue, anchor: .center)
                    }
                }
            }
        }
    }
}

struct HexColorField: View {
    @Binding var value: String
    var placeholder = ""

    var body: some View {
        HStack(spacing: 3) {
            RoundedRectangle(cornerRadius: 3)
                .fill(value.isEmpty ? Theme.accentColor : Color(hex: value))
                .frame(width: 18, height: 16)
                .overlay(RoundedRectangle(cornerRadius: 3).stroke(Theme.border, lineWidth: 1))
            TextField(placeholder, text: $value)
                .textFieldStyle(.plain)
                .font(.system(size: 9, design: .monospaced))
                .frame(width: 70)
                .padding(.horizontal, 4)
                .padding(.vertical, 2)
                .background(Theme.field)
                .clipShape(RoundedRectangle(cornerRadius: 3))
        }
    }
}
