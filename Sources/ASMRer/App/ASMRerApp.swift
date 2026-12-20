import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        if let icon = appIcon {
            NSApp.applicationIconImage = icon
        }
        NSApp.activate(ignoringOtherApps: true)
        if ProcessInfo.processInfo.environment["ASMRER_DEMO"] == "about" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.showAboutPanel() }
        }
    }

    /// The icon shipped in the module resources.
    var appIcon: NSImage? {
        guard let url = Bundle.module.url(forResource: "app-icon", withExtension: "png") else {
            return nil
        }
        return NSImage(contentsOf: url)
    }

    /// Shows the standard About panel with the app icon, version,
    /// copyright and development period.
    func showAboutPanel() {
        let credits = NSAttributedString(
            string: "\(AppInfo.tagline)\n\(AppInfo.copyright)\n开发时间：\(AppInfo.developmentPeriod)",
            attributes: [
                .font: NSFont.systemFont(ofSize: 11),
                .foregroundColor: NSColor.secondaryLabelColor,
            ])
        var options: [NSApplication.AboutPanelOptionKey: Any] = [
            .applicationName: AppInfo.name,
            .version: AppInfo.version,
            .credits: credits,
        ]
        if let icon = appIcon {
            options[.applicationIcon] = icon
        }
        NSApp.orderFrontStandardAboutPanel(options: options)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        // Stay resident in the menu bar; "退出 ASMRer" in that menu quits.
        false
    }

    func applicationShouldHandleReopen(
        _ sender: NSApplication, hasVisibleWindows flag: Bool
    ) -> Bool {
        if !flag {
            sender.windows.first(where: { $0.canBecomeMain })?.makeKeyAndOrderFront(nil)
        }
        return true
    }
}

@main
struct ASMRerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup("ASMRer") {
            RootView(model: model, player: model.player)
                .frame(minWidth: 700, minHeight: 560)
        }
        .defaultSize(width: 1180, height: 780)
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("关于 \(AppInfo.name)") { delegate.showAboutPanel() }
            }
            CommandGroup(replacing: .appSettings) {
                Button("设置…") { model.settingsOpen = true }
                    .keyboardShortcut(",", modifiers: .command)
            }
            CommandMenu("播放") {
                Button("播放 / 暂停") { model.togglePlay() }
                    .keyboardShortcut("p", modifiers: [.command, .option])
                Button("下一首") { model.playNext() }
                    .keyboardShortcut(.rightArrow, modifiers: [.command, .option])
                Button("上一首") { model.playPrevious() }
                    .keyboardShortcut(.leftArrow, modifiers: [.command, .option])
                Divider()
                Button("快进 15 秒") { model.seekBy(15) }
                Button("快退 15 秒") { model.seekBy(-15) }
                Divider()
                Button("切换循环模式") { model.player.cycleRepeat() }
                Button("切换随机播放") { model.player.toggleShuffle() }
                Button("调整音量") { model.setVolume(80) }
                Button("调整播放速度") { model.cycleSpeed() }
            }
            CommandMenu("导航") {
                Button("搜索作品") { model.selectTab(.search) }
                    .keyboardShortcut("f", modifiers: .command)
                Button("查看收藏") { model.selectTab(.favorites) }
                Button("查看播放历史") { model.selectTab(.history) }
                Button("查看我的列表") { model.selectTab(.playlists) }
                Button("刷新") { Task { await model.refreshCurrentList() } }
                    .keyboardShortcut("r", modifiers: .command)
            }
        }

        MenuBarExtra {
            StatusBarMenu(model: model)
        } label: {
            Label("ASMRer", systemImage: "waveform")
        }
        .menuBarExtraStyle(.menu)
    }
}
