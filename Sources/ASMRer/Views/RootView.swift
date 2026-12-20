import AVKit
import SwiftUI

struct RootView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var player: PlayerController

    @State private var nowPlayingOpen = false

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .bottom) {
                BackgroundLayer(model: model)
                if model.booted {
                    shell(width: geometry.size.width)
                } else {
                    BootView(model: model)
                }
                if nowPlayingOpen {
                    NowPlayingView(model: model, player: player, isPresented: $nowPlayingOpen)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                        .zIndex(2)
                }
                ToastStack(model: model)
                ModalHost(model: model)
            }
            .animation(.easeInOut(duration: 0.24), value: nowPlayingOpen)
        }
        .tint(Theme(name: model.settings.theme).accent)
        .environment(\.colorScheme, Theme.isDark ? .dark : .light)
        .background(Theme.canvas)
        .frame(minWidth: 700, minHeight: 560)
        .toolbar {
            ToolbarItem(placement: .navigation) {
                Button {
                    model.sidebarVisible.toggle()
                } label: {
                    Image(systemName: "sidebar.left")
                }
                .help(model.sidebarVisible ? model.t("隐藏边栏") : model.t("显示边栏"))
            }
        }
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

    // MARK: - Shell

    private func shell(width: CGFloat) -> some View {
        VStack(spacing: 0) {
            ZStack(alignment: .topTrailing) {
                HStack(spacing: 0) {
                    if model.sidebarVisible {
                        SidebarView(model: model)
                            .transition(.move(edge: .leading).combined(with: .opacity))
                        Rectangle().fill(Theme.hairline).frame(width: 1)
                    }
                    contentColumn
                    if model.queueOpen && width >= 1000 {
                        Rectangle().fill(Theme.hairline).frame(width: 1)
                        QueuePanel(model: model, player: player)
                            .frame(width: 300)
                    }
                }
                .animation(.easeInOut(duration: 0.2), value: model.sidebarVisible)
                if model.queueOpen && width < 1000 {
                    QueuePanel(model: model, player: player)
                        .frame(width: min(320, width - 48))
                        .background(Theme.backgroundSecondary)
                        .shadow(color: .black.opacity(0.28), radius: 22, x: -6, y: 0)
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                }
            }
            .animation(.easeInOut(duration: 0.22), value: model.queueOpen)

            if model.subtitleOpen {
                SubtitlePanel(model: model, player: player)
            }
            if model.settings.showStatusBar {
                PlayerBar(model: model, player: player) {
                    if player.state.current != nil { nowPlayingOpen = true }
                }
            }
        }
    }

    private var contentColumn: some View {
        VStack(spacing: 0) {
            ContentTopBar(model: model)
            if model.settings.proxy.isEmpty && model.proxy.effectiveProxy == nil {
                ProxyBanner(model: model)
            }
            MainArea(model: model, player: player)
            if player.state.current?.mediaKind == "video" {
                VideoStage(player: player)
            }
        }
        .background(Theme.canvas)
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
                    Theme.canvas
                case .color:
                    Color(hex: model.settings.backgroundColor)
                        .opacity(model.settings.backgroundOpacity / 100)
                        .background(Theme.canvas)
                case .image:
                    if let image = model.backgroundImage {
                        positioned(image, in: geometry.size)
                            .opacity(model.settings.backgroundOpacity / 100)
                            .clipped()
                            .background(Theme.canvas)
                    } else {
                        Theme.canvas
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

// MARK: - Proxy banner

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
            .padding(.vertical, 4)
            .background(Color(hex: "#e0a458").opacity(0.12))
        }
        .buttonStyle(.plain)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.hairline).frame(height: 1) }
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
                    case .recommend:
                        HomeView(model: model, player: player)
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
            .padding(.horizontal, 22)
            .padding(.top, 14)
            .padding(.bottom, 22)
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
        .overlay(alignment: .top) { Rectangle().fill(Theme.hairline).frame(height: 1) }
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
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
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
