import AVKit
import SwiftUI

struct RootView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var player: PlayerController

    var body: some View {
        ZStack(alignment: .bottom) {
            BackgroundLayer(model: model)
            VStack(spacing: 0) {
                if !model.booted {
                    BootView(model: model)
                } else {
                    HeaderView(model: model)
                    TabBarView(model: model)
                    if model.settings.proxy.isEmpty && model.proxy.effectiveProxy == nil {
                        ProxyBanner(model: model)
                    }
                    MainArea(model: model, player: player)
                    if player.state.current?.mediaKind == "video" {
                        VideoStage(player: player)
                    }
                    if model.subtitleOpen {
                        SubtitlePanel(model: model, player: player)
                    }
                    if model.queueOpen {
                        QueuePanel(model: model, player: player)
                    }
                    if player.state.current != nil {
                        PlayerBar(model: model, player: player)
                    }
                }
            }
            .padding(.horizontal, 5)

            ToastStack(model: model)
            ModalHost(model: model)
        }
        .tint(Theme(name: model.settings.theme).accent)
        .environment(\.colorScheme, Theme.isDark ? .dark : .light)
        .background(Theme.background)
        .frame(minWidth: 340, minHeight: 620)
        .task {
            if !model.booted { await model.bootstrap() }
        }
        .onAppear { applyWindowAppearance() }
        .onChange(of: model.settings.appearance) { _, _ in applyWindowAppearance() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
            model.flush()
        }
    }

    /// Keeps the native title bar / controls in sync with the in-app theme.
    private func applyWindowAppearance() {
        NSApp.appearance = NSAppearance(named: Theme.isDark ? .darkAqua : .aqua)
    }
}

// MARK: - Background

struct BackgroundLayer: View {
    @ObservedObject var model: AppModel

    var body: some View {
        GeometryReader { geometry in
            Group {
                switch model.settings.backgroundType {
                case .none:
                    Theme.background
                case .color:
                    Color(hex: model.settings.backgroundColor)
                        .opacity(model.settings.backgroundOpacity / 100)
                        .background(Theme.background)
                case .image:
                    if let image = model.backgroundImage {
                        positioned(image, in: geometry.size)
                            .opacity(model.settings.backgroundOpacity / 100)
                            .clipped()
                            .background(Theme.background)
                    } else {
                        Theme.background
                    }
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    /// Approximates CSS `background-size` + `background-position` + `scale`.
    private func positioned(_ image: NSImage, in size: CGSize) -> some View {
        let settings = model.settings
        let imageSize = image.size
        guard imageSize.width > 0, imageSize.height > 0, size.width > 0, size.height > 0 else {
            return AnyView(Color.clear)
        }
        let scaleX = size.width / imageSize.width
        let scaleY = size.height / imageSize.height
        let displayScale: CGFloat
        switch settings.backgroundFit {
        case .cover: displayScale = max(scaleX, scaleY)
        case .contain: displayScale = min(scaleX, scaleY)
        case .stretch: displayScale = scaleX
        }
        let display = CGSize(
            width: imageSize.width * displayScale,
            height: settings.backgroundFit == .stretch ? size.height : imageSize.height * displayScale
        )
        let overflowX = display.width - size.width
        let overflowY = display.height - size.height
        let x = (settings.backgroundPositionX / 100) * overflowX
        let y = (settings.backgroundPositionY / 100) * overflowY
        return AnyView(
            Image(nsImage: image)
                .resizable()
                .frame(width: display.width, height: display.height)
                .scaleEffect(settings.backgroundZoom)
                .offset(x: -x, y: -y)
                .frame(width: size.width, height: size.height, alignment: .topLeading)
        )
    }
}

// MARK: - Boot

struct BootView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(spacing: 10) {
            Spacer()
            ZStack {
                Circle().fill(Theme.accentColor.opacity(0.14)).frame(width: 52, height: 52)
                Image(systemName: "sparkles")
                    .font(.system(size: 26))
                    .foregroundStyle(Theme.accentColor)
            }
            if let error = model.bootError, !model.booting {
                Text(error)
                    .font(.system(size: 11))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Color(hex: "#ff8a8a"))
                    .frame(maxWidth: 260)
                Button(model.t("重试")) {
                    Task { await model.retryBootstrap() }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            } else {
                HStack(spacing: 6) {
                    LoadingSpinner(size: 14)
                    Text(model.t("正在连接 asmr.one…"))
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.textMuted)
                }
            }
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Header

struct HeaderView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        HStack(spacing: 8) {
            ZStack {
                Circle().fill(Theme.accentColor).frame(width: 21, height: 21)
                Image(systemName: "music.note")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white)
            }
            Text("ASMR.ONE")
                .font(.system(size: 11.5, weight: .bold))
                .tracking(0.6)
                .foregroundStyle(Theme.textPrimary)
            Spacer()
            Button {
                model.loginOpen = true
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: model.user.isGuest ? "person.crop.circle" : "arrow.right.square")
                        .font(.system(size: 12))
                    Text(model.user.isGuest ? model.t("访客") : model.user.name)
                        .lineLimit(1)
                }
                .font(.system(size: 10))
                .foregroundStyle(model.user.isGuest ? Theme.accentColor : Theme.textMuted)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .overlay(Capsule().stroke(model.user.isGuest ? Theme.accentColor : Theme.border, lineWidth: 1))
                .clipShape(Capsule())
            }
            .buttonStyle(.plain)
            .help(model.user.isGuest ? model.t("访客账号，点击登录") : model.t("已登录：\(model.user.name)"))
            IconButton(systemName: "gearshape", size: 15, tooltip: model.t("设置")) {
                model.settingsOpen = true
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.border).frame(height: 1) }
    }
}

// MARK: - Tabs

struct TabBarView: View {
    @ObservedObject var model: AppModel

    private func badge(for tab: Tab) -> Int? {
        switch tab {
        case .favorites:
            return model.favoriteCount > 0 ? model.favoriteCount : nil
        case .history:
            return model.historyEntries.isEmpty ? nil : model.historyEntries.count
        case .playlists:
            return model.playlists.isEmpty ? nil : model.playlists.count
        case .downloads:
            let active = model.downloads.tasks.filter {
                ["queued", "downloading", "paused"].contains($0.status.rawValue)
            }.count
            return active > 0 ? active : nil
        default:
            return nil
        }
    }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 2) {
                ForEach(Tab.allCases) { tab in
                    let active = model.tab == tab && model.detail == nil
                    Button {
                        model.selectTab(tab)
                    } label: {
                        HStack(spacing: 2) {
                            Text(model.t(tab.label))
                            if let count = badge(for: tab) {
                                Text("\(count)")
                                    .font(.system(size: 9))
                                    .opacity(0.8)
                            }
                        }
                        .font(.system(size: 11, weight: active ? .semibold : .regular))
                        .foregroundStyle(active ? Theme.accentColor : Theme.textMuted)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(active ? Theme.accentColor.opacity(0.14) : .clear)
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
        }
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.border).frame(height: 1) }
    }
}

struct ProxyBanner: View {
    @ObservedObject var model: AppModel

    var body: some View {
        Button {
            model.settingsOpen = true
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "globe").font(.system(size: 11))
                Text(model.t("未配置代理，若无法加载请点此设置"))
            }
            .font(.system(size: 10))
            .foregroundStyle(Color(hex: "#e0a458"))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 3)
            .background(Color(hex: "#e0a458").opacity(0.12))
        }
        .buttonStyle(.plain)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.border).frame(height: 1) }
    }
}

// MARK: - Main area

struct MainArea: View {
    @ObservedObject var model: AppModel
    @ObservedObject var player: PlayerController

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                if model.detailLoading && model.detail == nil {
                    HStack(spacing: 6) {
                        LoadingSpinner(size: 14)
                        Text(model.t("加载中…")).smallText().mutedText()
                    }
                    .padding(20)
                } else if let error = model.detailError, model.detail == nil {
                    StateBlock(
                        icon: "exclamationmark.triangle", text: error, error: true,
                        actionTitle: model.t("重试"),
                        action: { Task { await model.openDetail(model.detailStack.first?.work.id ?? 0, push: false) } }
                    )
                } else if let detail = model.detail {
                    WorkDetailView(model: model, player: player, payload: detail)
                } else {
                    switch model.tab {
                    case .search:
                        SearchView(model: model)
                    case .random:
                        RandomView(model: model, player: player)
                    case .playlists:
                        PlaylistsView(model: model, player: player)
                    case .local:
                        LocalView(model: model, player: player)
                    case .downloads:
                        DownloadView(model: model, downloads: model.downloads)
                    case .stats:
                        StatsView(model: model)
                    default:
                        WorkListView(model: model, player: player, tab: model.tab)
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 10)
            .padding(.top, 8)
            .padding(.bottom, 14)
        }
        .frame(maxHeight: .infinity)
        .scrollIndicators(.automatic)
    }
}

// MARK: - Video

struct VideoStage: View {
    @ObservedObject var player: PlayerController
    @State private var fullscreen = false

    var body: some View {
        ZStack(alignment: .topTrailing) {
            VideoPlayer(player: player.av)
                .frame(maxWidth: .infinity)
                .frame(height: 220)
                .background(.black)
            IconButton(systemName: "arrow.up.left.and.arrow.down.right", size: 12) {
                fullscreen = true
            }
            .padding(6)
        }
        .overlay(alignment: .top) { Rectangle().fill(Theme.border).frame(height: 1) }
        .sheet(isPresented: $fullscreen) {
            VideoPlayer(player: player.av)
                .frame(minWidth: 640, minHeight: 400)
        }
    }
}

// MARK: - Toasts

struct ToastStack: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(spacing: 5) {
            ForEach(model.toasts) { entry in
                HStack(spacing: 6) {
                    Rectangle().fill(entry.kind.color).frame(width: 3)
                    Text(model.t(entry.message))
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 2)
                    IconButton(systemName: "xmark", size: 8) { model.dismissToast(entry.id) }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(Theme.panel)
                .clipShape(RoundedRectangle(cornerRadius: 4))
                .shadow(color: .black.opacity(0.35), radius: 10, y: 2)
            }
        }
        .padding(.horizontal, 10)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .allowsHitTesting(true)
    }
}

// MARK: - Modal host

struct ModalHost: View {
    @ObservedObject var model: AppModel

    var body: some View {
        Group {
            if model.loginOpen {
                LoginDialog(model: model)
            } else if let target = model.favoriteTarget {
                FavoriteDialog(model: model, target: target)
            } else if let target = model.playlistTarget {
                AddToPlaylistDialog(model: model, work: target)
            } else if let request = model.playlistEditor {
                PlaylistEditorDialog(model: model, request: request)
            } else if model.settingsOpen {
                SettingsDialog(model: model)
            } else if model.backgroundCropOpen {
                BackgroundCropDialog(model: model)
            } else if let resource = model.resourcePreview {
                ResourcePreviewDialog(model: model, resource: resource)
            } else if let target = model.dlsiteTarget {
                DlsiteReviewsDialog(model: model, work: target)
            } else if let request = model.confirmRequest {
                ConfirmDialog(model: model, request: request)
            }
        }
    }
}
