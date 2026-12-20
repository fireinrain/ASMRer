import SwiftUI

// MARK: - Now Playing

/// Immersive full-window player. Normal mode mirrors the "全屏播放" design;
/// the lyrics button switches to the centered "歌词视图".
struct NowPlayingView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var player: PlayerController
    @Binding var isPresented: Bool

    @State private var lyricsMode = false
    @State private var lastActive: Int?
    @State private var sleepOpen = false
    @State private var dragging = false
    @State private var dragValue: Double = 0

    private var state: PlayerState { player.state }
    private var current: QueueItem? { state.current }
    private var active: Int? { model.activeCueIndex() }
    private var waiting: Int? { model.waitingCueIndex() }

    private var remaining: String {
        let value = max(0, state.duration - (dragging ? dragValue : state.position))
        return "-" + Format.duration(value)
    }

    var body: some View {
        GeometryReader { geometry in
            let queueWidth = model.queueOpen ? min(330, geometry.size.width * 0.42) : 0
            ZStack {
                background(size: geometry.size)

                VStack(spacing: 0) {
                    header
                    Spacer(minLength: 16)
                    if lyricsMode {
                        lyrics
                    } else {
                        trackInfo
                    }
                    Spacer(minLength: 16)
                    controls
                }
                .padding(.horizontal, 34)
                .padding(.trailing, queueWidth)
                .padding(.vertical, 22)

                if model.queueOpen {
                    HStack(spacing: 0) {
                        Spacer(minLength: 0)
                        QueuePanel(model: model, player: player)
                            .frame(width: min(330, geometry.size.width * 0.42))
                            .background(Theme.backgroundSecondary)
                            .shadow(color: .black.opacity(0.4), radius: 30, x: -10, y: 0)
                    }
                    .transition(.move(edge: .trailing).combined(with: .opacity))
                }
            }
            .animation(.easeInOut(duration: 0.22), value: model.queueOpen)
        }
        .onAppear { ensureSubtitle() }
        .onChange(of: current?.key) { _, _ in ensureSubtitle() }
        .background(
            Button("") { isPresented = false }
                .keyboardShortcut(.escape, modifiers: [])
                .opacity(0)
                .frame(width: 0, height: 0)
        )
    }

    private func ensureSubtitle() {
        guard let track = current?.subtitle else { return }
        guard model.subtitle.cues.isEmpty, !model.subtitle.loading else { return }
        Task { await model.loadSubtitle(track) }
    }

    // MARK: Background

    private func background(size: CGSize) -> some View {
        ZStack {
            Color.black
            Group {
                if let current, !current.coverUrl.isEmpty {
                    RemoteImage(url: current.coverUrl)
                } else {
                    Color.black
                }
            }
            .frame(width: size.width, height: size.height)
            .scaleEffect(1.3)
            .saturation(1.3)
            .blur(radius: 90)
            .opacity(0.85)

            LinearGradient(
                colors: [.black.opacity(0.45), .black.opacity(0.65), .black.opacity(0.88)],
                startPoint: .top, endPoint: .bottom
            )
        }
        .ignoresSafeArea()
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 8) {
            Button {
                isPresented = false
            } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 30, height: 30)
                    .background(.white.opacity(0.12))
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .help(model.t("收起"))

            Spacer(minLength: 0)

            NowIconButton(
                icon: "list.bullet", size: 13, active: model.queueOpen,
                help: model.t("播放队列")
            ) {
                model.queueOpen.toggle()
            }
            NowIconButton(
                icon: "quote.bubble", size: 13, active: lyricsMode,
                help: model.t("歌词")
            ) {
                lyricsMode.toggle()
            }
        }
    }

    // MARK: Track info

    private var trackInfo: some View {
        VStack(spacing: 8) {
            Text(current?.trackTitle ?? "")
                .font(.system(size: 26, weight: .bold))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .lineLimit(2)
            Text(current?.workTitle ?? "")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.white.opacity(0.62))
                .multilineTextAlignment(.center)
                .lineLimit(1)
        }
        .frame(maxWidth: 720)
    }

    // MARK: Lyrics

    private var lyrics: some View {
        VStack(spacing: 10) {
            Text(current?.trackTitle ?? "")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white.opacity(0.45))
                .lineLimit(1)

            if model.subtitle.loading {
                HStack(spacing: 6) {
                    LoadingSpinner(size: 12)
                    Text(model.t("正在载入字幕…")).font(.system(size: 11))
                }
                .foregroundStyle(.white.opacity(0.55))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let error = model.subtitle.error {
                Text(error)
                    .font(.system(size: 11))
                    .foregroundStyle(Color(hex: "#ff9b9b"))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if model.subtitle.cues.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "quote.bubble")
                        .font(.system(size: 26))
                        .foregroundStyle(.white.opacity(0.22))
                    Text(current?.subtitle == nil ? model.t("这条音轨没有字幕。") : model.t("字幕为空。"))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.white.opacity(0.45))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 8) {
                            ForEach(model.subtitle.cues) { cue in
                                let isActive = cue.id == active
                                let isWaiting = cue.id == waiting
                                Button {
                                    model.seekToCue(cue)
                                } label: {
                                    Text(cue.text)
                                        .font(.system(
                                            size: isActive ? 23 : 17,
                                            weight: isActive ? .bold : .regular
                                        ))
                                        .foregroundStyle(.white.opacity(
                                            isActive ? 1 : isWaiting ? 0.62 : 0.34
                                        ))
                                        .multilineTextAlignment(.center)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 3)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .id(cue.id)
                            }
                        }
                        .padding(.horizontal, 10)
                    }
                    .onChange(of: active) { _, newValue in
                        guard newValue != lastActive else { return }
                        lastActive = newValue
                        if let target = newValue ?? waiting {
                            withAnimation(.easeInOut(duration: 0.3)) {
                                proxy.scrollTo(target, anchor: .center)
                            }
                        }
                    }
                    .onAppear {
                        if let target = active ?? waiting {
                            proxy.scrollTo(target, anchor: .center)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: 700, maxHeight: 400)
    }

    // MARK: Controls

    private var controls: some View {
        VStack(spacing: 12) {
            HStack(spacing: 30) {
                NowIconButton(
                    icon: "shuffle", size: 15, active: state.shuffle,
                    help: model.t("随机播放")
                ) { player.toggleShuffle() }

                NowIconButton(icon: "backward.fill", size: 19, help: model.t("上一首")) {
                    player.previous()
                }

                Button {
                    player.toggle()
                } label: {
                    ZStack {
                        if state.loading {
                            LoadingSpinner(size: 22).foregroundStyle(.white)
                        } else {
                            Image(systemName: state.playing ? "pause.fill" : "play.fill")
                                .font(.system(size: 34, weight: .bold))
                                .foregroundStyle(.white)
                        }
                    }
                    .frame(width: 56, height: 56)
                }
                .buttonStyle(.plain)

                NowIconButton(icon: "forward.fill", size: 19, help: model.t("下一首")) {
                    player.next()
                }

                NowIconButton(
                    icon: state.repeatMode == .one ? "repeat.1" : "repeat",
                    size: 15, active: state.repeatMode != .off, help: model.t("循环模式")
                ) { player.cycleRepeat() }
            }

            HStack(spacing: 10) {
                Text(Format.duration(dragging ? dragValue : state.position))
                    .frame(width: 40, alignment: .leading)
                TrackSlider(
                    value: dragging ? dragValue : state.position,
                    range: 0...max(state.duration, 0.01),
                    enabled: state.duration > 0,
                    tint: .white,
                    track: .white.opacity(0.22),
                    onChanged: { value in
                        dragging = true
                        dragValue = value
                    },
                    onCommit: { value in
                        dragging = false
                        player.seek(value)
                    }
                )
                Text(remaining)
                    .frame(width: 44, alignment: .trailing)
            }
            .font(.system(size: 9.5).monospacedDigit())
            .foregroundStyle(.white.opacity(0.55))
            .frame(maxWidth: 640)

            HStack(spacing: 10) {
                NowIconButton(
                    icon: state.volume == 0 ? "speaker.slash" : "speaker.wave.2",
                    size: 11, help: model.t("静音")
                ) { model.toggleMute() }

                VolumeSlider(
                    value: state.volume,
                    tint: .white.opacity(0.7),
                    track: .white.opacity(0.18)
                ) { value in
                    model.setVolume(value)
                }
                .frame(width: 90)

                AirPlayButton(dark: true)
                    .frame(width: 20, height: 18)
                    .help("AirPlay")

                Spacer(minLength: 12)

                Button {
                    model.cycleSpeed()
                } label: {
                    Text(String(format: "%.2fx", state.speed))
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.7))
                        .padding(.horizontal, 6)
                        .frame(height: 20)
                        .overlay(
                            RoundedRectangle(cornerRadius: 5)
                                .stroke(.white.opacity(0.2), lineWidth: 1)
                        )
                }
                .buttonStyle(.plain)

                ZStack(alignment: .topTrailing) {
                    NowIconButton(
                        icon: "timer", size: 12, active: model.sleepDeadline != nil,
                        help: model.t("定时停止")
                    ) { sleepOpen.toggle() }
                    if model.sleepDeadline != nil {
                        TimelineView(.periodic(from: .now, by: 1)) { context in
                            Text(remainingSleep(from: context.date))
                                .font(.system(size: 7.5, design: .monospaced))
                                .foregroundStyle(Theme.accentColor)
                                .offset(x: 7, y: -5)
                        }
                    }
                }
                .popover(isPresented: $sleepOpen, arrowEdge: .top) {
                    SleepMenu(model: model) { sleepOpen = false }
                }
            }
            .frame(maxWidth: 640)
        }
    }

    private func remainingSleep(from date: Date) -> String {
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

// MARK: - Now Playing controls

/// White-on-artwork icon button used by the now-playing screen.
struct NowIconButton: View {
    var icon: String
    var size: CGFloat = 13
    var active = false
    var help: String?
    var action: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: size, weight: .medium))
                .foregroundStyle(
                    active ? Theme.accentColor
                        : .white.opacity(hovering ? 1 : 0.68)
                )
                .frame(width: size + 14, height: size + 14)
                .background(hovering ? .white.opacity(0.1) : .clear)
                .clipShape(Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(help ?? "")
    }
}
