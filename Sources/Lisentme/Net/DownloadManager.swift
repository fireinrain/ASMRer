import Foundation
import AppKit

// MARK: - Manifest

/// `manifest.json` written inside every downloaded work directory.
struct LocalManifest: Codable {
    struct Subtitle: Codable {
        var title: String
        var file: String
        var format: String
    }

    struct Track: Codable {
        var title: String
        var duration: Double?
        var file: String
        var subtitle: Subtitle?
    }

    struct Folder: Codable {
        var key: String
        var title: String
        var tracks: [Track]
    }

    var version: Int = 1
    var workId: Int
    var title: String
    var circleName: String
    var sourceId: String?
    var cover: String?
    var sourceUrl: String?
    var folders: [Folder] = []
    var bytes: Int64 = 0
    var downloadedAt: Double = 0
}

// MARK: - File spec

struct DownloadFileSpec {
    var relativePath: String
    var url: String
    var size: Int64
    var folderKey: String
    var folderTitle: String
    var trackTitle: String
    var duration: Double
    var subtitleRelativePath: String?
    var subtitleTitle: String?
    var subtitleFormat: String?
    var isCover = false
}

// MARK: - Single file fetch

/// Streams one file to disk with a URLSession data delegate and reports
/// byte progress. One fetch runs at a time per download job.
private final class FileFetch: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let destination: URL
    private let onProgress: (Int64, Int64) -> Void
    private let onDone: (Result<Void, Error>) -> Void
    private var session: URLSession!
    private var task: URLSessionDataTask!
    private var handle: FileHandle?
    private var received: Int64 = 0
    private var expected: Int64 = 0
    private let lock = NSLock()
    private var cancelled = false
    private var finished = false

    init(
        request: URLRequest, destination: URL,
        onProgress: @escaping (Int64, Int64) -> Void,
        onDone: @escaping (Result<Void, Error>) -> Void
    ) {
        self.destination = destination
        self.onProgress = onProgress
        self.onDone = onDone
        super.init()
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 60
        configuration.timeoutIntervalForResource = 3600
        session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
        task = session.dataTask(with: request)
    }

    func start() {
        FileManager.default.createFile(atPath: destination.path, contents: nil)
        handle = try? FileHandle(forWritingTo: destination)
        task.resume()
    }

    func cancel() {
        lock.lock()
        cancelled = true
        lock.unlock()
        task.cancel()
    }

    var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }

    private func finish(_ result: Result<Void, Error>) {
        lock.lock()
        if finished {
            lock.unlock()
            return
        }
        finished = true
        lock.unlock()
        try? handle?.close()
        handle = nil
        if case .failure = result {
            try? FileManager.default.removeItem(at: destination)
        }
        onDone(result)
        session.finishTasksAndInvalidate()
    }

    func urlSession(
        _ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            completionHandler(.cancel)
            finish(.failure(HTTPError.status(http.statusCode, nil)))
            return
        }
        expected = response.expectedContentLength
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard !isCancelled else { return }
        try? handle?.write(contentsOf: data)
        received += Int64(data.count)
        onProgress(received, expected)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error {
            finish(.failure(error))
        } else {
            finish(.success(()))
        }
    }
}

// MARK: - Job

@MainActor
private final class DownloadJob {
    var task: DownloadTask
    var files: [DownloadFileSpec] = []
    var completed: Set<String> = []
    var paused = false
    var cancelled = false
    var current: FileFetch?
    var directory = ""
    var work: WorkSummary
    var coverRelative: String?

    init(task: DownloadTask, work: WorkSummary) {
        self.task = task
        self.work = work
    }

    var completedBytes: Int64 {
        files.reduce(0) { total, file in
            completed.contains(file.relativePath) ? total + file.size : total
        }
    }
}

// MARK: - Manager

/// Download queue, progress, manifests and the local library, a port of
/// `src/downloadManager.ts`.
@MainActor
final class DownloadManager: ObservableObject {
    @Published private(set) var tasks: [DownloadTask] = []

    var downloadDirProvider: () -> String = { "" }
    var settingsProvider: () -> AppSettings = { AppSettings() }
    var http: HTTPClient?
    var media: MediaServer?
    var onToast: ((String, String) -> Void)?
    var onLocalChanged: (([LocalWork]) -> Void)?
    var onTasksChanged: (() -> Void)?

    private var jobs: [String: DownloadJob] = [:]
    private var queue: [String] = []
    private var active = 0
    private let maxActive = 2
    private var usageCache: (size: Int64, at: Date)?

    private static let persistence = AppPaths.support.appendingPathComponent("downloads.json")

    init() {
        restore()
    }

    var downloadDir: String { downloadDirProvider() }

    // MARK: Persistence

    private func persist() {
        let publicTasks = tasks
            .filter { !["queued", "downloading"].contains($0.status.rawValue) }
            .prefix(60)
        if let data = try? JSONEncoder().encode(Array(publicTasks)) {
            try? data.write(to: Self.persistence, options: .atomic)
        }
        onTasksChanged?()
    }

    private func restore() {
        guard let data = try? Data(contentsOf: Self.persistence),
              var saved = try? JSONDecoder().decode([DownloadTask].self, from: data)
        else { return }
        for index in saved.indices {
            if saved[index].status == .downloading || saved[index].status == .queued {
                saved[index].status = .cancelled
                saved[index].error = "应用重启，下载已中断。"
            }
        }
        tasks = saved
    }

    // MARK: Directory helpers

    static func safeName(_ value: String) -> String {
        var text = value
        for character in ["/", "\\", ":", "*", "?", "\"", "<", ">", "|"] {
            text = text.replacingOccurrences(of: character, with: "_")
        }
        text = text.replacingOccurrences(
            of: "\\s+", with: " ", options: .regularExpression
        ).trimmingCharacters(in: .whitespaces)
        if text.count > 120 { text = String(text.prefix(120)) }
        return text.isEmpty ? "untitled" : text
    }

    private func workDirectory(_ work: WorkSummary) -> String {
        (downloadDir as NSString).appendingPathComponent(
            Self.safeName("\(work.title) [\(work.id)]")
        )
    }

    func setDownloadDir(_ dir: String) -> Bool {
        guard !dir.isEmpty else { return false }
        return true // the setting itself is persisted by AppModel
    }

    private func updateUsageCache() {
        let total = listLocal().reduce(Int64(0)) { $0 + $1.bytes }
        usageCache = (total, Date())
    }

    private func localUsage() -> Int64 {
        if let usageCache, Date().timeIntervalSince(usageCache.at) < 30 { return usageCache.size }
        let total = listLocal().reduce(Int64(0)) { $0 + $1.bytes }
        usageCache = (total, Date())
        return total
    }

    // MARK: Public API

    func list() -> [DownloadTask] {
        let activeStatuses: Set<DownloadStatus> = [.downloading, .queued, .paused]
        let sorted = tasks.sorted { lhs, rhs in
            let lhsActive = activeStatuses.contains(lhs.status)
            let rhsActive = activeStatuses.contains(rhs.status)
            if lhsActive != rhsActive { return lhsActive }
            return (lhs.finishedAt ?? lhs.startedAt) > (rhs.finishedAt ?? rhs.startedAt)
        }
        return sorted
    }

    func start(work: WorkSummary, tracks: WorkTracks) {
        let id = String(work.id)
        if let existing = tasks.first(where: { $0.id == id }) {
            if existing.status == .paused {
                resume(id)
                return
            }
            if [.queued, .downloading, .completed].contains(existing.status) { return }
        }
        guard !downloadDir.isEmpty else {
            onToast?("未设置下载目录。", "error")
            return
        }
        let preference = settingsProvider().downloadPreference
        var files = Self.buildFiles(work: work, tracks: tracks, preference: preference)
        guard !files.isEmpty else {
            onToast?("这个作品没有可下载的资源。", "error")
            return
        }
        let coverExt = (URL(string: work.mainCoverRemoteUrl ?? work.coverRemoteUrl ?? "")?.pathExtension ?? "jpg")
        let coverRelative = "cover.\(coverExt.isEmpty ? "jpg" : coverExt)"
        if let cover = work.mainCoverRemoteUrl ?? work.coverRemoteUrl, !cover.isEmpty {
            files.append(DownloadFileSpec(
                relativePath: coverRelative, url: cover, size: 0,
                folderKey: "", folderTitle: "", trackTitle: "", duration: 0,
                isCover: true
            ))
        }

        let limit = Size.parse(settingsProvider().downloadLimit) ?? 10 * 1024 * 1024 * 1024
        let usage = localUsage() + tasks.filter {
            ["queued", "downloading", "paused"].contains($0.status.rawValue)
        }.reduce(Int64(0)) { $0 + $1.bytesDone }
        let needed = files.reduce(Int64(0)) { $0 + $1.size }
        if usage + needed > limit {
            onToast?(
                "下载空间超过限制：已用 \(Size.format(usage))，至少还需要 \(Size.format(needed))，上限 \(Size.format(limit))。",
                "error"
            )
            return
        }

        let task = DownloadTask(
            id: id, workId: work.id, title: work.title, coverUrl: work.coverUrl,
            status: .queued, filesTotal: files.count, filesDone: 0,
            bytesTotal: needed, bytesDone: 0, folder: workDirectory(work),
            error: nil, startedAt: Date().timeIntervalSince1970 * 1000, finishedAt: nil
        )
        let job = DownloadJob(task: task, work: work)
        job.files = files
        job.directory = task.folder
        job.coverRelative = coverRelative
        jobs[id] = job
        upsert(task)
        queue.append(id)
        pump()
    }

    func pause(_ id: String) {
        guard let job = jobs[id] else {
            if let index = tasks.firstIndex(where: { $0.id == id }), tasks[index].status == .queued {
                tasks[index].status = .paused
                queue.removeAll { $0 == id }
                persist()
            }
            return
        }
        if job.task.status == .queued {
            queue.removeAll { $0 == id }
            job.task.status = .paused
            upsert(job.task)
            persist()
            return
        }
        job.paused = true
        job.current?.cancel()
        upsert(job.task)
    }

    func resume(_ id: String) {
        guard let job = jobs[id], job.task.status == .paused else {
            if let index = tasks.firstIndex(where: { $0.id == id }), tasks[index].status == .paused {
                tasks[index].status = .queued
                tasks[index].error = nil
                tasks[index].finishedAt = nil
                queue.append(id)
                upsert(tasks[index])
                pump()
            }
            return
        }
        job.paused = false
        job.cancelled = false
        job.task.status = .queued
        job.task.error = nil
        job.task.finishedAt = nil
        upsert(job.task)
        queue.append(id)
        pump()
    }

    func cancel(_ id: String) {
        guard let job = jobs[id] else {
            if let task = tasks.first(where: { $0.id == id }),
               [.queued, .paused].contains(task.status) {
                if let index = tasks.firstIndex(where: { $0.id == id }) {
                    tasks[index].status = .cancelled
                    tasks[index].finishedAt = Date().timeIntervalSince1970 * 1000
                }
                queue.removeAll { $0 == id }
                try? FileManager.default.removeItem(atPath: task.folder)
                persist()
            }
            return
        }
        job.cancelled = true
        job.current?.cancel()
        if job.task.status == .queued {
            queue.removeAll { $0 == id }
            finishCancelled(job)
        }
        upsert(job.task)
    }

    func clearFinished() {
        let keep = tasks.filter { ["queued", "downloading", "paused"].contains($0.status.rawValue) }
        tasks = keep
        jobs = jobs.filter { entry in keep.contains { $0.id == entry.key } }
        persist()
    }

    private func upsert(_ task: DownloadTask) {
        if let index = tasks.firstIndex(where: { $0.id == task.id }) {
            tasks[index] = task
        } else {
            tasks.append(task)
        }
        if let job = jobs[task.id] { job.task = task }
    }

    private func finishCancelled(_ job: DownloadJob) {
        job.task.status = .cancelled
        job.task.finishedAt = Date().timeIntervalSince1970 * 1000
        try? FileManager.default.removeItem(atPath: job.directory)
        upsert(job.task)
        persist()
        jobs.removeValue(forKey: job.task.id)
    }

    // MARK: Queue pump

    private func pump() {
        while active < maxActive, !queue.isEmpty {
            let id = queue.removeFirst()
            guard let job = jobs[id], job.task.status == .queued else { continue }
            active += 1
            Task {
                await run(job)
                active -= 1
                pump()
            }
        }
    }

    private func run(_ job: DownloadJob) async {
        job.task.status = .downloading
        upsert(job.task)
        try? FileManager.default.createDirectory(
            atPath: job.directory, withIntermediateDirectories: true
        )
        let limit = Size.parse(settingsProvider().downloadLimit) ?? 10 * 1024 * 1024 * 1024
        let usageBase = localUsage() + tasks.filter {
            $0.id != job.task.id && ["queued", "downloading", "paused"].contains($0.status.rawValue)
        }.reduce(Int64(0)) { $0 + $1.bytesDone }

        for file in job.files where !job.completed.contains(file.relativePath) {
            if job.paused || job.cancelled { break }
            let destination = URL(fileURLWithPath: (job.directory as NSString).appendingPathComponent(file.relativePath))
            try? FileManager.default.createDirectory(
                at: destination.deletingLastPathComponent(), withIntermediateDirectories: true
            )
            guard let http = http else {
                job.task.status = .failed
                job.task.error = "网络客户端不可用。"
                upsert(job.task)
                persist()
                return
            }
            var request = URLRequest(url: URL(string: file.url) ?? URL(string: "https://asmr.one")!)
            request.setValue(
                "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/134.0.0.0 Safari/537.36",
                forHTTPHeaderField: "User-Agent"
            )
            request.setValue("https://asmr.one/", forHTTPHeaderField: "Referer")
            request.setValue("*/*", forHTTPHeaderField: "Accept")
            request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")

            let id = job.task.id
            let filePath = file.relativePath
            let fileSize = file.size
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                var resumed = false
                let fetcher = FileFetch(
                    request: request,
                    destination: destination,
                    onProgress: { received, expected in
                        Task { @MainActor [weak self] in
                            guard let self else { return }
                            self.handleProgress(
                                id: id, filePath: filePath, fileSize: fileSize,
                                received: received, expected: expected,
                                usageBase: usageBase, limit: limit
                            )
                        }
                    },
                    onDone: { result in
                        Task { @MainActor in
                            if case let .failure(error) = result {
                                job.task.error = error.localizedDescription
                            }
                            if !resumed {
                                resumed = true
                                continuation.resume()
                            }
                        }
                    }
                )
                job.current = fetcher
                fetcher.start()
            }
            job.current = nil
            if job.cancelled || job.paused { break }
            if job.task.error != nil {
                job.task.status = .failed
                upsert(job.task)
                persist()
                return
            }
            job.completed.insert(file.relativePath)
            job.task.filesDone += 1
            upsert(job.task)
        }

        if job.cancelled {
            finishCancelled(job)
            return
        }
        if job.paused {
            job.task.status = .paused
            upsert(job.task)
            persist()
            return
        }
        writeManifest(job)
        job.task.status = .completed
        job.task.finishedAt = Date().timeIntervalSince1970 * 1000
        upsert(job.task)
        persist()
        usageCache = nil
        onToast?("已下载「\(job.task.title)」。", "success")
        onLocalChanged?(listLocal())
    }

    private func handleProgress(
        id: String, filePath: String, fileSize: Int64, received: Int64, expected: Int64,
        usageBase: Int64, limit: Int64
    ) {
        guard let job = jobs[id], !job.cancelled, !job.paused else { return }
        // bytesDone = fully completed files + progress of the current file.
        job.task.bytesDone = job.completedBytes + received
        if job.task.bytesTotal < job.task.bytesDone { job.task.bytesTotal = job.task.bytesDone }
        if usageBase + job.task.bytesDone > limit {
            job.task.error = "下载空间超过限制，已停止下载并清理。"
            job.cancelled = true
            job.current?.cancel()
        }
        let now = Date().timeIntervalSince1970
        if now - lastEmit > 0.2 {
            lastEmit = now
            upsert(job.task)
        }
        _ = filePath
        _ = fileSize
        _ = expected
    }

    private var lastEmit: TimeInterval = 0

    private func writeManifest(_ job: DownloadJob) {
        var folders: [String: LocalManifest.Folder] = [:]
        var order: [String] = []
        for file in job.files where !file.isCover && job.completed.contains(file.relativePath) {
            if folders[file.folderKey] == nil {
                folders[file.folderKey] = LocalManifest.Folder(
                    key: file.folderKey, title: file.folderTitle, tracks: []
                )
                order.append(file.folderKey)
            }
            guard file.subtitleRelativePath == nil else { continue }
            folders[file.folderKey]?.tracks.append(LocalManifest.Track(
                title: file.trackTitle,
                duration: file.duration > 0 ? file.duration : nil,
                file: file.relativePath,
                subtitle: file.subtitleRelativePath.map {
                    LocalManifest.Subtitle(
                        title: file.subtitleTitle ?? "", file: $0,
                        format: file.subtitleFormat ?? "vtt"
                    )
                }
            ))
        }
        let bytes = job.files.reduce(Int64(0)) { total, file in
            guard job.completed.contains(file.relativePath) else { return total }
            let path = (job.directory as NSString).appendingPathComponent(file.relativePath)
            let size = (try? FileManager.default.attributesOfItem(atPath: path)[.size] as? Int64) ?? 0
            return total + (size ?? 0)
        }
        let manifest = LocalManifest(
            workId: job.work.id,
            title: job.work.title,
            circleName: job.work.circleName,
            sourceId: job.work.sourceId.isEmpty ? nil : job.work.sourceId,
            cover: job.coverRelative,
            sourceUrl: job.work.sourceUrl,
            folders: order.compactMap { folders[$0] },
            bytes: bytes,
            downloadedAt: Date().timeIntervalSince1970 * 1000
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted]
        if let data = try? encoder.encode(manifest) {
            try? data.write(
                to: URL(fileURLWithPath: (job.directory as NSString).appendingPathComponent("manifest.json"))
            )
        }
    }

    // MARK: Local library

    func findManifest(workId: Int) -> (LocalManifest, String)? {
        guard !downloadDir.isEmpty else { return nil }
        let entries = (try? FileManager.default.contentsOfDirectory(atPath: downloadDir)) ?? []
        for entry in entries {
            let dir = (downloadDir as NSString).appendingPathComponent(entry)
            let path = (dir as NSString).appendingPathComponent("manifest.json")
            guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)),
                  let manifest = try? JSONDecoder().decode(LocalManifest.self, from: data),
                  manifest.workId == workId
            else { continue }
            return (manifest, dir)
        }
        return nil
    }

    func listLocal() -> [LocalWork] {
        guard !downloadDir.isEmpty else { return [] }
        let entries = (try? FileManager.default.contentsOfDirectory(atPath: downloadDir)) ?? []
        var works: [LocalWork] = []
        for entry in entries {
            let dir = (downloadDir as NSString).appendingPathComponent(entry)
            let path = (dir as NSString).appendingPathComponent("manifest.json")
            guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)),
                  let manifest = try? JSONDecoder().decode(LocalManifest.self, from: data)
            else { continue }
            let cover = manifest.cover.map { media?.localUrl((dir as NSString).appendingPathComponent($0)) ?? "" } ?? ""
            let trackCount = manifest.folders.reduce(0) { $0 + $1.tracks.count }
            works.append(LocalWork(
                workId: manifest.workId, title: manifest.title, circleName: manifest.circleName,
                sourceId: manifest.sourceId, coverUrl: cover, directory: dir,
                trackCount: trackCount, bytes: manifest.bytes, downloadedAt: manifest.downloadedAt
            ))
        }
        return works.sorted { $0.downloadedAt > $1.downloadedAt }
    }

    func removeLocal(workId: Int) throws {
        guard let (_, dir) = findManifest(workId: workId) else {
            throw HTTPError.server("本地作品不存在或已被删除。")
        }
        try FileManager.default.removeItem(atPath: dir)
        usageCache = nil
        tasks.removeAll { $0.workId == workId }
        persist()
        onLocalChanged?(listLocal())
    }

    func playLocal(workId: Int, folderKey: String? = nil, startIndex: Int = 0) -> [QueueItem] {
        guard let (manifest, dir) = findManifest(workId: workId) else { return [] }
        let folder = manifest.folders.first { $0.key == folderKey } ?? manifest.folders.first
        guard let folder else { return [] }
        let cover = manifest.cover.map {
            media?.localUrl((dir as NSString).appendingPathComponent($0)) ?? ""
        } ?? ""
        var items: [QueueItem] = []
        for track in folder.tracks {
            let file = (dir as NSString).appendingPathComponent(track.file)
            var subtitle: SubtitleTrack?
            if let sub = track.subtitle {
                let subtitlePath = (dir as NSString).appendingPathComponent(sub.file)
                subtitle = SubtitleTrack(
                    url: media?.localUrl(subtitlePath) ?? "", remoteUrl: "local:\(subtitlePath)",
                    format: sub.format, title: sub.title
                )
            }
            items.append(QueueItem(
                key: "local:\(workId):\(track.file)", workId: workId, workTitle: manifest.title,
                trackTitle: track.title, url: media?.localUrl(file) ?? "", remoteUrl: "local:\(file)",
                duration: track.duration ?? 0, coverUrl: cover,
                coverRemoteUrl: manifest.cover.map { "local:\((dir as NSString).appendingPathComponent($0))" } ?? "",
                folder: folder.key, sourceId: manifest.sourceId ?? "", mediaKind: "audio",
                subtitle: subtitle
            ))
        }
        if startIndex > 0, startIndex < items.count {
            return Array(items[startIndex...]) + Array(items[..<startIndex])
        }
        return items
    }

    // MARK: File plan

    static func buildFiles(
        work: WorkSummary, tracks: WorkTracks, preference: DownloadPreference
    ) -> [DownloadFileSpec] {
        let selected: [MediaResource]
        switch preference {
        case .all:
            selected = tracks.resources
        case .displayed:
            selected = tracks.groups.flatMap(\.resources)
        case .default:
            var values = tracks.groups.filter { $0.kind != .media }.flatMap(\.resources)
            values += tracks.groups.first { $0.key == tracks.selectedGroup }?.resources ?? []
            selected = values
        }
        let media = selected.filter { $0.kind == .audio || $0.kind == .video }
        let texts = selected.filter { $0.kind == .text }
        let others = selected.filter { $0.kind != .audio && $0.kind != .video && $0.kind != .text }

        // Pair subtitles with media.
        var usedTexts = Set<String>()
        var subtitleFor: [String: MediaResource] = [:]
        for item in media {
            if let subtitle = item.subtitle,
               let exact = texts.first(where: { $0.remoteUrl == subtitle.remoteUrl }) {
                subtitleFor[item.key] = exact
                usedTexts.insert(exact.key)
                continue
            }
            let base = stripExtension(item.title).lowercased()
            let candidates = texts.filter { text in
                guard !usedTexts.contains(text.key) else { return false }
                let name = stripExtension(text.title).lowercased()
                return name == base || name.hasPrefix(base + ".") || name.hasPrefix(base + " ")
                    || name.hasPrefix(base + "_")
            }
            .sorted { rank($0) < rank($1) }
            if let match = candidates.first {
                subtitleFor[item.key] = match
                usedTexts.insert(match.key)
            }
        }
        var ordered: [MediaResource] = media
        ordered += texts.filter { !usedTexts.contains($0.key) }
        ordered += others

        var files: [DownloadFileSpec] = []
        var usedPaths = Set<String>()
        var seenUrls = Set<String>()
        for resource in ordered {
            guard !seenUrls.contains(resource.remoteUrl) else { continue }
            seenUrls.insert(resource.remoteUrl)
            let format = resource.format.isEmpty
                ? (URL(string: resource.remoteUrl)?.pathExtension ?? "")
                : resource.format
            let ext = format.isEmpty ? "" : ".\(format.lowercased())"
            let base = Self.safeName(stripExtension(resource.title))
            let groupTitle: String
            switch resource.kind {
            case .audio: groupTitle = format.isEmpty ? "AUDIO" : format.uppercased()
            case .video: groupTitle = format.isEmpty ? "VIDEO" : format.uppercased()
            case .text: groupTitle = "字幕"
            case .image: groupTitle = "图片"
            default: groupTitle = "其他"
            }
            let relative = uniquePath("\(groupTitle)/\(base)\(ext)", used: &usedPaths)
            let paired = subtitleFor[resource.key]
            let subtitleRelative = paired.map { text in
                let textExt = text.format.isEmpty ? "" : ".\(text.format.lowercased())"
                return uniquePath("字幕/\(Self.safeName(stripExtension(text.title)))\(textExt)", used: &usedPaths)
            }
            files.append(DownloadFileSpec(
                relativePath: relative, url: resource.remoteUrl, size: Int64(resource.size),
                folderKey: resource.kind == .text ? "subtitle" : groupTitle,
                folderTitle: resource.kind == .text ? "字幕" : groupTitle,
                trackTitle: resource.title, duration: resource.duration,
                subtitleRelativePath: subtitleRelative, subtitleTitle: paired?.title,
                subtitleFormat: paired?.format
            ))
            if let paired {
                let textExt = paired.format.isEmpty ? "" : ".\(paired.format.lowercased())"
                _ = textExt
            }
        }
        // Standalone subtitle files that were not paired still get downloaded.
        for text in texts where !usedTexts.contains(text.key) && !seenUrls.contains(text.remoteUrl) {
            seenUrls.insert(text.remoteUrl)
            let ext = text.format.isEmpty ? "" : ".\(text.format.lowercased())"
            let relative = uniquePath("字幕/\(Self.safeName(stripExtension(text.title)))\(ext)", used: &usedPaths)
            files.append(DownloadFileSpec(
                relativePath: relative, url: text.remoteUrl, size: Int64(text.size),
                folderKey: "subtitle", folderTitle: "字幕", trackTitle: text.title,
                duration: text.duration
            ))
        }
        return files
    }

    private static func rank(_ resource: MediaResource) -> Int {
        switch resource.format.lowercased() {
        case "vtt": 0
        case "srt": 1
        case "txt": 2
        default: 3
        }
    }

    private static func stripExtension(_ value: String) -> String {
        value.replacingOccurrences(
            of: "\\.[a-z0-9]{2,5}$", with: "", options: [.regularExpression, .caseInsensitive]
        )
    }

    private static func uniquePath(_ path: String, used: inout Set<String>) -> String {
        var candidate = path
        var counter = 2
        while used.contains(candidate.lowercased()) {
            let ext = (candidate as NSString).pathExtension
            let base = (candidate as NSString).deletingPathExtension
            candidate = ext.isEmpty ? "\(base) (\(counter))" : "\(base) (\(counter)).\(ext)"
            counter += 1
        }
        used.insert(candidate.lowercased())
        return candidate
    }
}
