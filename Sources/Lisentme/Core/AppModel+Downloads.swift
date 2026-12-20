import AppKit
import Foundation

extension AppModel {
    // MARK: - Downloads

    func startDownload(_ payload: DetailPayload) {
        if settings.downloadDir.isEmpty {
            guard pickDownloadDir() else {
                toast(t("已取消选择下载目录。"), .info)
                return
            }
        }
        downloads.start(work: payload.work.summary, tracks: payload.tracks)
    }

    @discardableResult
    func pickDownloadDir() -> Bool {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = t("选择")
        panel.message = t("选择作品下载目录")
        guard panel.runModal() == .OK, let url = panel.url else { return false }
        updateSetting(\.downloadDir, url.path)
        return true
    }

    func pickBackgroundImage() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.image]
        panel.prompt = t("选择")
        panel.message = t("选择背景图片")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        updateSetting(\.backgroundType, .image)
        updateSetting(\.backgroundImage, url.path)
    }

    func openDirectory(_ path: String) {
        guard !path.isEmpty else { return }
        NSWorkspace.shared.open(URL(fileURLWithPath: path))
    }

    func openExternal(_ value: String) {
        guard let url = URL(string: value), ["http", "https"].contains(url.scheme?.lowercased() ?? "") else {
            toast(t("只能打开 http(s) 链接。"), .error)
            return
        }
        NSWorkspace.shared.open(url)
    }

    func copyToClipboard(_ value: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(value, forType: .string)
    }

    func removeLocal(_ work: LocalWork) async {
        do {
            try downloads.removeLocal(workId: work.workId)
            localWorks = downloads.listLocal()
            toast(t("已删除本地作品。"), .success)
        } catch {
            toast(error.localizedDescription, .error)
        }
    }

    // MARK: - Media cache

    func refreshCacheInfo() {
        mediaCacheInfo = media.cache.info()
    }

    func clearMediaCache() {
        _ = media.cache.clear()
        mediaCacheInfo = media.cache.info()
        toast(t("媒体缓存已清空。"), .success)
    }

    // MARK: - Confirmations

    func perform(_ request: ConfirmRequest) async {
        confirmRequest = nil
        switch request.kind {
        case let .deletePlaylist(playlist):
            await deletePlaylist(playlist)
        case let .deleteLocal(work):
            await removeLocal(work)
        case .resetStats:
            resetStats()
        }
    }

    func resetStatsConfirm() {
        askResetStats()
    }

    // MARK: - Misc

    func preferredAudioLabel(_ value: PreferredAudio) -> String {
        switch value {
        case .auto: t("自动（mp3 > flac > wav > opus > m4a > aac）")
        case .mp3: t("优先 MP3")
        case .flac: t("优先 FLAC")
        case .wav: t("优先 WAV")
        case .opus: t("优先 OPUS")
        case .m4a: t("优先 M4A")
        case .aac: t("优先 AAC")
        }
    }

    func sortOrderLabel(_ order: SortOrder) -> String {
        switch order {
        case .release: t("发售时间")
        case .createDate: t("收录时间")
        case .rating, .rateAverage: t("评分")
        case .dlCount: t("销量")
        case .price: t("价格")
        case .reviewCount: t("评价数")
        case .id: "ID"
        case .random: t("随机")
        }
    }

    var sortOrders: [SortOrder] {
        [.release, .createDate, .rating, .dlCount, .price, .reviewCount, .id, .random]
    }
}
