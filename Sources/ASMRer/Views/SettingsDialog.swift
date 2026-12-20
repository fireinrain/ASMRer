import SwiftUI

struct SettingsDialog: View {
    @ObservedObject var model: AppModel

    @State private var original: AppSettings?
    @State private var testing = false
    @State private var testMessage: String?
    @State private var testOK = false
    @State private var section: SettingsTab = .playback

    private enum SettingsTab: String, CaseIterable, Identifiable {
        case playback, appearance, subtitle, network, dlsite, downloads

        var id: String { rawValue }

        var title: String {
            switch self {
            case .playback: "播放"
            case .appearance: "外观"
            case .subtitle: "字幕"
            case .network: "网络"
            case .dlsite: "DLsite 评论"
            case .downloads: "下载与本地"
            }
        }

        var icon: String {
            switch self {
            case .playback: "play.circle"
            case .appearance: "paintbrush"
            case .subtitle: "captions.bubble"
            case .network: "network"
            case .dlsite: "bubble.left.and.bubble.right"
            case .downloads: "arrow.down.circle"
            }
        }
    }

    var body: some View {
        ZStack {
            Theme.overlay
                .ignoresSafeArea()
                .onTapGesture { close() }

            GeometryReader { geometry in
                let showAbout = geometry.size.width >= 880
                HStack(alignment: .top, spacing: 0) {
                    rail
                    Rectangle().fill(Theme.hairline).frame(width: 1)
                    VStack(spacing: 0) {
                        header
                        ScrollView {
                            sectionContent
                                .padding(16)
                        }
                        footer
                    }
                    .frame(maxWidth: .infinity)
                    if showAbout {
                        Rectangle().fill(Theme.hairline).frame(width: 1)
                        aboutColumn
                    }
                }
                .frame(
                    width: min(820, geometry.size.width - 36),
                    height: min(540, geometry.size.height - 36)
                )
                .background(Theme.panel)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(Theme.border, lineWidth: 1)
                )
                .shadow(color: .black.opacity(0.4), radius: 34, y: 10)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            if model.backgroundCropOpen {
                BackgroundCropDialog(model: model)
            }
        }
        .onAppear {
            if original == nil { original = model.settings }
            model.refreshCacheInfo()
        }
        .background(
            Button("") { close() }
                .keyboardShortcut(.escape, modifiers: [])
                .opacity(0)
                .frame(width: 0, height: 0)
        )
    }

    // MARK: Chrome

    private var rail: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 7) {
                ZStack {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [Theme.accentColor, Theme.accentColor.opacity(0.6)],
                                startPoint: .topLeading, endPoint: .bottomTrailing
                            )
                        )
                    Image(systemName: "waveform")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white)
                }
                .frame(width: 22, height: 22)
                Text("ASMRer")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Theme.textPrimary)
            }
            .padding(.horizontal, 8)
            .padding(.bottom, 14)

            ForEach(SettingsTab.allCases) { item in
                Button {
                    section = item
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: item.icon)
                            .font(.system(size: 11))
                            .frame(width: 16)
                        Text(model.t(item.title))
                            .font(.system(size: 12, weight: section == item ? .semibold : .regular))
                            .lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .foregroundStyle(section == item ? Theme.accentColor : Theme.textSecondary)
                    .padding(.horizontal, 8)
                    .frame(height: 28)
                    .background(section == item ? Theme.selectionFill : .clear)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .frame(width: 158)
        .background(Theme.sidebar)
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text(model.t(section.title))
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(Theme.textPrimary)
            Spacer()
            IconButton(systemName: "xmark", size: 11) { close() }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Theme.hairline).frame(height: 1)
        }
    }

    @ViewBuilder
    private var sectionContent: some View {
        switch section {
        case .playback: playbackSection
        case .appearance: appearanceSection
        case .subtitle: subtitleSection
        case .network: networkSection
        case .dlsite: dlsiteSection
        case .downloads: downloadSection
        }
    }

    private var aboutColumn: some View {
        VStack(spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Theme.accentColor, Theme.accentColor.opacity(0.6)],
                            startPoint: .topLeading, endPoint: .bottomTrailing
                        )
                    )
                Image(systemName: "waveform")
                    .font(.system(size: 24, weight: .bold))
                    .foregroundStyle(.white)
            }
            .frame(width: 64, height: 64)
            .shadow(color: Theme.accentColor.opacity(0.3), radius: 10, y: 4)

            Text("ASMRer")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(Theme.textPrimary)
            Text("\(model.t("版本")) \(AppInfo.version)")
                .font(.system(size: 9.5))
                .foregroundStyle(Theme.textMuted)
            Text(AppInfo.tagline)
                .font(.system(size: 9.5))
                .foregroundStyle(Theme.textMuted)
                .multilineTextAlignment(.center)

            Rectangle().fill(Theme.hairline).frame(height: 1).padding(.vertical, 6)

            Button {
                NSWorkspace.shared.open(URL(fileURLWithPath: AppPaths.support.path))
            } label: {
                Label(model.t("数据目录"), systemImage: "folder")
                    .font(.system(size: 10))
            }
            .buttonStyle(.plain)
            .foregroundStyle(Theme.accentColor)

            Spacer(minLength: 0)
            Text(AppInfo.copyright)
                .font(.system(size: 8.5))
                .foregroundStyle(Theme.textMuted.opacity(0.8))
        }
        .padding(14)
        .frame(width: 176)
        .background(Theme.canvas)
    }

    private var footer: some View {
        HStack(spacing: 6) {
            Spacer()
            Button(model.t("取消")) { cancel() }
                .buttonStyle(.bordered)
                .controlSize(.small)
            Button(model.t("保存")) { close() }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .overlay(alignment: .top) {
            Rectangle().fill(Theme.hairline).frame(height: 1)
        }
    }

    private func close() {
        model.settingsOpen = false
    }

    private func cancel() {
        if let original { model.applySettings(original) }
        close()
    }

    // MARK: Network

    private var proxyDescription: String {
        switch model.settings.proxyMode {
        case .auto: model.t("先探测系统 / 环境代理，可用则使用；否则回退到自定义代理，最后直连。")
        case .system: model.t("只使用系统 / 环境代理；不可用时直连，不使用自定义代理。")
        case .custom: model.t("只使用下面的自定义代理；不可用时直连。")
        case .direct: model.t("不使用应用代理，始终直连。")
        }
    }

    private var networkSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionLabel(text: model.t("网络"))
            VStack(alignment: .leading, spacing: 2) {
                FieldLabel(text: model.t("代理模式"))
                Picker("", selection: model.binding(\.proxyMode)) {
                    Text(model.t("自动（优先系统代理）")).tag(ProxyMode.auto)
                    Text(model.t("仅系统代理")).tag(ProxyMode.system)
                    Text(model.t("仅自定义代理")).tag(ProxyMode.custom)
                    Text(model.t("直连")).tag(ProxyMode.direct)
                }
                .labelsHidden()
                .controlSize(.small)
                FieldHint(text: proxyDescription)
            }

            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    FieldLabel(text: model.t("自定义代理"))
                    Spacer()
                    Toggle(model.t("强制使用"), isOn: model.binding(\.forceCustomProxy))
                        .toggleStyle(.checkbox)
                        .font(.system(size: 9.5))
                }
                TextField("socks5://127.0.0.1:7890", text: model.binding(\.proxy))
                    .inputStyle()
                    .disabled(model.settings.proxyMode == .system || model.settings.proxyMode == .direct)
                FieldHint(text: model.t("支持 http://、https://、socks5://；留空表示不使用自定义代理。自动模式下作为系统代理不可用时的回退。"))
            }

            VStack(alignment: .leading, spacing: 2) {
                FieldLabel(text: model.t("API 节点"))
                Picker("", selection: model.binding(\.apiMirror)) {
                    Text(model.t("自动（延迟最低）")).tag(ApiMirrorId.auto)
                    ForEach(ApiMirror.builtIn) { mirror in
                        Text("\(mirror.label) · \(mirror.url)").tag(mirror.id)
                    }
                    Text(model.t("自定义")).tag(ApiMirrorId.custom)
                }
                .labelsHidden()
                .controlSize(.small)
            }

            VStack(alignment: .leading, spacing: 2) {
                FieldLabel(text: model.t("API 地址"))
                TextField("https://api.asmr-200.com/api/", text: model.binding(\.apiBaseUrl))
                    .inputStyle()
                    .disabled(model.settings.apiMirror != .custom)
                if model.settings.apiMirror != .custom {
                    FieldHint(text: model.t("由上方节点决定；选择「自定义」后可编辑。"))
                }
            }

            HStack(spacing: 6) {
                Button {
                    Task { await model.probeMirrorsNow() }
                } label: {
                    HStack(spacing: 3) {
                        if model.mirrorProbing { LoadingSpinner(size: 9) }
                        Text(model.t("检测节点延迟"))
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
                .disabled(model.mirrorProbing)
                if !model.apiMirrorProbes.isEmpty {
                    FlowLayout(spacing: 3) {
                        ForEach(model.apiMirrorProbes) { probe in
                            Text("\(probe.mirror.label): \(probe.ok ? "\(Int(probe.latency)) ms" : "不可用")")
                                .font(.system(size: 8.5))
                                .foregroundStyle(probe.ok ? Theme.success : Theme.danger)
                                .padding(.horizontal, 3)
                                .frame(height: 14)
                                .background(Color.gray.opacity(0.12))
                                .clipShape(RoundedRectangle(cornerRadius: 3))
                                .help(probe.error ?? probe.mirror.url)
                        }
                    }
                }
            }

            HStack(spacing: 6) {
                Button {
                    Task { await testConnection() }
                } label: {
                    HStack(spacing: 3) {
                        if testing { LoadingSpinner(size: 9) }
                        Text(model.t("测试连接"))
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
                .disabled(testing)
                Button {
                    Task { await model.detectProxy(); model.applyNetwork() }
                } label: {
                    Label(model.t("检测代理"), systemImage: "arrow.clockwise")
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
                if let testMessage {
                    HStack(spacing: 2) {
                        Image(systemName: testOK ? "checkmark.circle" : "xmark.circle")
                        Text(testMessage).lineLimit(2)
                    }
                    .font(.system(size: 9))
                    .foregroundStyle(testOK ? Theme.success : Theme.danger)
                }
            }

            proxyStatusCard
        }
    }

    private func testConnection() async {
        testing = true
        model.configureProxy()
        _ = await model.proxy.refresh(forceDetection: true, probeAll: true)
        model.applyNetwork()
        do {
            let latency = try await model.api.ping()
            testMessage = model.t("连接成功，耗时 \(Int(latency)) ms。")
            testOK = true
        } catch {
            testMessage = error.localizedDescription
            testOK = false
        }
        testing = false
    }

    private var proxyStatusCard: some View {
        VStack(alignment: .leading, spacing: 3) {
            if let resolution = model.proxyResolution {
                HStack(spacing: 4) {
                    Text(model.t("当前生效："))
                    Text(resolution.effective.isEmpty ? model.t("直连") : resolution.effective)
                        .font(.system(size: 9, design: .monospaced))
                    Text(sourceLabel(resolution.source))
                        .font(.system(size: 8.5))
                        .padding(.horizontal, 3)
                        .background(Color.gray.opacity(0.16))
                        .clipShape(RoundedRectangle(cornerRadius: 3))
                    Spacer()
                    Text("\(model.t("已保存配置")) · \(resolution.candidates.count) \(model.t("个候选"))")
                        .font(.system(size: 8.5))
                        .foregroundStyle(Theme.textMuted)
                }
                ForEach(resolution.candidates) { candidate in
                    HStack(spacing: 4) {
                        Text(candidate.origin).foregroundStyle(Theme.textMuted).lineLimit(1)
                        Text(candidate.url.isEmpty ? model.t("直连") : candidate.url)
                            .font(.system(size: 8.5, design: .monospaced))
                            .lineLimit(1)
                        Spacer()
                        Text(candidate.ok ? "可用 · \(Int(candidate.latency)) ms" : (candidate.error ?? "不可用"))
                            .foregroundStyle(candidate.ok ? Theme.success : Theme.danger)
                            .lineLimit(1)
                    }
                    .font(.system(size: 8.5))
                }
            } else {
                Text(model.t("尚未探测代理。点击「检测代理」查看系统代理状态。"))
                    .font(.system(size: 9))
                    .foregroundStyle(Theme.textMuted)
            }
        }
        .padding(6)
        .background(Theme.card)
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Theme.border, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .font(.system(size: 9.5))
    }

    private func sourceLabel(_ source: ProxySource) -> String {
        switch source {
        case .system: model.t("系统代理")
        case .custom: model.t("自定义代理")
        case .direct: model.t("直连")
        }
    }

    // MARK: Appearance

    private var appearanceSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionLabel(text: model.t("外观"))
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    FieldLabel(text: model.t("语言"))
                    Picker("", selection: model.binding(\.language)) {
                        ForEach(Language.allCases, id: \.self) { language in
                            Text(language.label).tag(language)
                        }
                    }
                    .labelsHidden()
                    .controlSize(.small)
                }
                VStack(alignment: .leading, spacing: 2) {
                    FieldLabel(text: model.t("主题"))
                    HStack(spacing: 5) {
                        ForEach(ThemeName.allCases, id: \.self) { name in
                            Circle()
                                .fill(Color(hex: name.accentHex))
                                .frame(width: 20, height: 20)
                                .overlay(
                                    Circle().stroke(
                                        model.settings.theme == name ? Theme.textPrimary : .clear, lineWidth: 2
                                    )
                                )
                                .onTapGesture { model.updateSetting(\.theme, name) }
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 2) {
                    FieldLabel(text: model.t("外观模式"))
                    Picker("", selection: model.binding(\.appearance)) {
                        Text(model.t("浅色")).tag(AppearanceMode.light)
                        Text(model.t("深色")).tag(AppearanceMode.dark)
                    }
                    .labelsHidden()
                    .controlSize(.small)
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                FieldLabel(text: model.t("播放器背景"))
                Picker("", selection: model.binding(\.backgroundType)) {
                    Text(model.t("默认")).tag(BackgroundType.none)
                    Text(model.t("纯色")).tag(BackgroundType.color)
                    Text(model.t("图片")).tag(BackgroundType.image)
                }
                .labelsHidden()
                .controlSize(.small)
            }
            if model.settings.backgroundType == .color {
                HStack(spacing: 4) {
                    FieldLabel(text: model.t("背景颜色"))
                    HexColorField(value: model.binding(\.backgroundColor))
                }
            }
            if model.settings.backgroundType == .image {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 4) {
                        FieldLabel(text: model.t("背景图片"))
                        TextField(model.t("选择一张图片"), text: model.binding(\.backgroundImage))
                            .inputStyle()
                            .disabled(true)
                        Button(model.t("选择")) { model.pickBackgroundImage() }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                    }
                    if !model.settings.backgroundImage.isEmpty {
                        FieldHint(text: model.settings.backgroundImage)
                    }
                    let builtins = model.builtinBackgrounds()
                    if !builtins.isEmpty {
                        VStack(alignment: .leading, spacing: 2) {
                            FieldLabel(text: model.t("内置背景"))
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 4) {
                                    ForEach(builtins, id: \.self) { name in
                                        let selected = model.settings.backgroundImage == "builtin:\(name)"
                                        ZStack {
                                            if let path = AppModel.builtinBackgroundsDir?.appendingPathComponent(name).path,
                                               let image = NSImage(contentsOfFile: path) {
                                                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
                                            } else {
                                                Theme.field
                                            }
                                        }
                                        .frame(width: 54, height: 34)
                                        .clipShape(RoundedRectangle(cornerRadius: 4))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 4)
                                                .stroke(selected ? Theme.accentColor : Theme.border, lineWidth: 1)
                                        )
                                        .onTapGesture {
                                            model.updateSetting(\.backgroundImage, "builtin:\(name)")
                                        }
                                    }
                                }
                            }
                        }
                    }
                    HStack(spacing: 6) {
                        FieldLabel(text: model.t("填充方式"))
                        Picker("", selection: model.binding(\.backgroundFit)) {
                            Text(model.t("铺满并裁剪")).tag(BackgroundFit.cover)
                            Text(model.t("完整显示")).tag(BackgroundFit.contain)
                            Text(model.t("拉伸铺满")).tag(BackgroundFit.stretch)
                        }
                        .labelsHidden()
                        .controlSize(.mini)
                        .frame(width: 120)
                        Button(model.t("调整图片位置 / 缩放")) {
                            if model.settings.backgroundImage.isEmpty {
                                model.toast(model.t("请先选择背景图片。"), .info)
                            } else {
                                model.backgroundCropOpen = true
                            }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                    }
                }
            }
            if model.settings.backgroundType != .none {
                HStack(spacing: 5) {
                    FieldLabel(text: model.t("背景透明度"))
                    Slider(value: model.binding(\.backgroundOpacity), in: 0...100)
                        .controlSize(.mini)
                    Text("\(Int(model.settings.backgroundOpacity))%")
                        .font(.system(size: 9).monospacedDigit())
                        .foregroundStyle(Theme.textMuted)
                        .frame(width: 34, alignment: .trailing)
                }
            }
        }
    }

    // MARK: Playback

    private var playbackSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionLabel(text: model.t("播放"))
            Grid(alignment: .leading, horizontalSpacing: 7, verticalSpacing: 5) {
                GridRow {
                    VStack(alignment: .leading, spacing: 2) {
                        FieldLabel(text: model.t("音源格式"))
                        Picker("", selection: model.binding(\.preferredAudio)) {
                            ForEach(PreferredAudio.allCases, id: \.self) { value in
                                Text(model.preferredAudioLabel(value)).tag(value)
                            }
                        }
                        .labelsHidden()
                        .controlSize(.mini)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        FieldLabel(text: model.t("每页数量"))
                        TextField("", value: model.binding(\.pageSize), format: .number)
                            .inputStyle()
                    }
                }
                GridRow {
                    VStack(alignment: .leading, spacing: 2) {
                        FieldLabel(text: model.t("默认音量"))
                        TextField("", value: model.binding(\.defaultVolume), format: .number)
                            .inputStyle()
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        FieldLabel(text: model.t("默认速度"))
                        TextField("", value: model.binding(\.defaultSpeed), format: .number)
                            .inputStyle()
                    }
                }
                GridRow {
                    VStack(alignment: .leading, spacing: 2) {
                        FieldLabel(text: model.t("请求超时（毫秒）"))
                        TextField("", value: model.binding(\.requestTimeout), format: .number)
                            .inputStyle()
                    }
                    Spacer()
                }
            }
            VStack(alignment: .leading, spacing: 3) {
                Toggle(model.t("优先进入包含效果音的音源文件夹"), isOn: model.binding(\.preferSoundEffect))
                Toggle(model.t("自动播放下一首"), isOn: model.binding(\.autoNext))
                Toggle(model.t("在列表中隐藏 R18 作品"), isOn: model.binding(\.hideNsfw))
                Toggle(model.t("显示状态栏播放控制"), isOn: model.binding(\.showStatusBar))
                Toggle(model.t("在状态栏同步显示字幕"), isOn: model.binding(\.subtitleStatusBar))
            }
            .toggleStyle(.checkbox)
            .font(.system(size: 10))
        }
    }

    // MARK: Subtitle

    private var subtitleSection: some View {
        VStack(alignment: .leading, spacing: 5) {
            SectionLabel(text: model.t("字幕弹窗外观"))
            HStack(spacing: 8) {
                HStack(spacing: 3) {
                    FieldLabel(text: model.t("文字颜色"))
                    HexColorField(value: model.binding(\.subtitleColor))
                }
                HStack(spacing: 3) {
                    FieldLabel(text: model.t("高亮颜色"))
                    HexColorField(value: model.binding(\.subtitleHighlightColor), placeholder: "跟随主题")
                }
            }
            HStack(spacing: 6) {
                FieldLabel(text: model.t("文字大小"))
                Slider(value: model.binding(\.subtitleFontSize), in: 8...24).controlSize(.mini)
                Text("\(Int(model.settings.subtitleFontSize))")
                    .font(.system(size: 9).monospacedDigit())
                    .foregroundStyle(Theme.textMuted)
            }
            FieldHint(text: model.t("仅影响字幕弹窗，不影响状态栏的字幕大小。"))
            HStack(spacing: 6) {
                FieldLabel(text: model.t("文字透明度"))
                Slider(value: model.binding(\.subtitleTextOpacity), in: 0...100).controlSize(.mini)
                Text("\(Int(model.settings.subtitleTextOpacity))%")
                    .font(.system(size: 9).monospacedDigit())
                    .foregroundStyle(Theme.textMuted)
            }
            HStack(spacing: 6) {
                FieldLabel(text: model.t("弹窗背景透明度"))
                Slider(value: model.binding(\.subtitleBackgroundOpacity), in: 0...100)
                    .controlSize(.mini)
                    .disabled(model.settings.subtitleBackgroundSync)
                Text("\(Int(model.settings.subtitleBackgroundSync ? model.settings.backgroundOpacity : model.settings.subtitleBackgroundOpacity))%")
                    .font(.system(size: 9).monospacedDigit())
                    .foregroundStyle(Theme.textMuted)
                Toggle(model.t("同步全局背景透明度"), isOn: model.binding(\.subtitleBackgroundSync))
                    .toggleStyle(.checkbox)
                    .font(.system(size: 9.5))
            }
            Button(model.t("恢复默认")) {
                model.updateSetting(\.subtitleColor, "#e0e0e0")
                model.updateSetting(\.subtitleHighlightColor, "")
                model.updateSetting(\.subtitleFontSize, 11)
                model.updateSetting(\.subtitleTextOpacity, 100)
                model.updateSetting(\.subtitleBackgroundOpacity, 100)
                model.updateSetting(\.subtitleBackgroundSync, false)
            }
            .buttonStyle(.bordered)
            .controlSize(.mini)
        }
    }

    // MARK: DLsite

    private var dlsiteSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            SectionLabel(text: model.t("DLsite 评论"))
            Toggle(model.t("开启 DLsite 评论获取"), isOn: model.binding(\.dlsiteReviews))
            Toggle(model.t("开启评论翻译"), isOn: model.binding(\.dlsiteTranslate))
                .disabled(!model.settings.dlsiteReviews)
            HStack(spacing: 6) {
                FieldLabel(text: model.t("翻译模式"))
                Picker("", selection: model.binding(\.dlsiteTranslateMode)) {
                    Text(model.t("自动（使用界面语言）")).tag("auto")
                    Text(model.t("手动")).tag("manual")
                }
                .labelsHidden()
                .controlSize(.mini)
                .frame(width: 150)
                .disabled(!model.settings.dlsiteReviews || !model.settings.dlsiteTranslate)
            }
            .toggleStyle(.checkbox)
            .font(.system(size: 10))
        }
    }

    // MARK: Downloads

    private var downloadSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionLabel(text: model.t("下载与本地"))
            HStack(spacing: 4) {
                FieldLabel(text: model.t("下载目录"))
                TextField(model.t("留空则第一次下载时选择"), text: model.binding(\.downloadDir))
                    .inputStyle()
                Button(model.t("选择")) { _ = model.pickDownloadDir() }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
            }
            FieldHint(text: model.t("作品的全部媒体文件会保存到该目录；第一次下载时若为空会弹出系统目录选择框。"))
            HStack(spacing: 6) {
                VStack(alignment: .leading, spacing: 2) {
                    FieldLabel(text: model.t("下载偏好"))
                    Picker("", selection: model.binding(\.downloadPreference)) {
                        Text(model.t("全部资源")).tag(DownloadPreference.all)
                        Text(model.t("详情页展示的全部资源")).tag(DownloadPreference.displayed)
                        Text(model.t("默认(非音频标签 + 默认音频格式)")).tag(DownloadPreference.default)
                    }
                    .labelsHidden()
                    .controlSize(.mini)
                    .frame(width: 230)
                }
                VStack(alignment: .leading, spacing: 2) {
                    FieldLabel(text: model.t("下载存储上限"))
                    TextField("10GB", text: model.binding(\.downloadLimit)).inputStyle()
                }
                VStack(alignment: .leading, spacing: 2) {
                    FieldLabel(text: model.t("媒体缓存上限"))
                    TextField("2GB", text: model.binding(\.cacheLimit)).inputStyle()
                }
            }
            HStack(spacing: 6) {
                Button(model.t("清空媒体缓存")) { model.clearMediaCache() }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                Text("\(Size.format(model.mediaCacheInfo.size)) / \(Size.format(model.mediaCacheInfo.limit)) · \(model.mediaCacheInfo.files) \(model.t("个文件"))")
                    .font(.system(size: 9))
                    .foregroundStyle(Theme.textMuted)
            }
        }
    }
}
