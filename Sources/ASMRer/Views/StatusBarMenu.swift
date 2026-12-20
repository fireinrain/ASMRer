import AppKit
import SwiftUI

/// Menu shown from the always-resident menu bar icon. Kept small on
/// purpose: transport, quick toggles and app-level actions.
struct StatusBarMenu: View {
    @ObservedObject var model: AppModel

    private var player: PlayerController { model.player }
    private var state: PlayerState { player.state }
    private var hasTrack: Bool { state.current != nil }

    private var repeatTitle: String {
        switch state.repeatMode {
        case .off: return model.t("循环模式：关闭")
        case .all: return model.t("循环模式：列表")
        case .one: return model.t("循环模式：单曲")
        }
    }

    var body: some View {
        if let current = state.current {
            Text(Format.truncate(current.trackTitle, 18))
            Text(Format.truncate(current.workTitle, 20))
            if model.settings.subtitleStatusBar, let index = model.activeCueIndex(),
               model.subtitle.cues.indices.contains(index) {
                Text(Format.truncate(model.subtitle.cues[index].text, 24))
            }
        } else {
            Text(model.t("未在播放"))
        }

        Divider()

        Button(state.playing ? model.t("暂停") : model.t("播放")) { player.toggle() }
            .disabled(!hasTrack)
        Button(model.t("上一首")) { player.previous() }
            .disabled(!hasTrack)
        Button(model.t("下一首")) { player.next() }
            .disabled(!hasTrack)

        Divider()

        Toggle(model.t("随机播放"), isOn: Binding(
            get: { state.shuffle },
            set: { value in if value != state.shuffle { player.toggleShuffle() } }
        ))
        Button(repeatTitle) { player.cycleRepeat() }

        Menu(model.t("音量")) {
            Button(model.t("静音")) { model.setVolume(0) }
            Divider()
            ForEach([25, 50, 75, 100], id: \.self) { value in
                Button("\(value)%") { model.setVolume(Double(value)) }
            }
        }

        Menu(model.t("定时停止")) {
            ForEach([15, 30, 45, 60], id: \.self) { minutes in
                Button("\(minutes) \(model.t("分"))") {
                    model.setSleepTimer(seconds: Double(minutes) * 60, label: "\(minutes) 分钟")
                }
            }
            if model.sleepDeadline != nil {
                Divider()
                Button(model.t("关闭定时")) { model.cancelSleepTimer() }
            }
        }

        Divider()

        Button(model.t("打开 ASMRer")) { showWindow() }
        Button(model.t("设置…")) {
            model.settingsOpen = true
            showWindow()
        }

        Divider()

        Button(model.t("退出 ASMRer")) { NSApp.terminate(nil) }
    }

    private func showWindow() {
        if let window = NSApp.windows.first(where: { $0.canBecomeMain }) {
            window.makeKeyAndOrderFront(nil)
        }
        NSApp.activate(ignoringOtherApps: true)
    }
}
