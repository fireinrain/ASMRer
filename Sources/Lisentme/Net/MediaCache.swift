import CryptoKit
import Foundation

/// On-disk LRU cache for streamed audio, mirroring the original
/// `src/mediaCache.ts`: files named `<sha1(url)><ext>`, evicted by access time.
final class MediaCache {
    struct Info: Sendable {
        var dir: String
        var size: Int64
        var limit: Int64
        var files: Int
    }

    private struct Entry {
        var name: String
        var size: Int64
        var at: Date
    }

    let directory: URL
    private var index: [String: Entry] = [:]
    private var didInit = false
    /// Reads the current `cacheLimit` setting, e.g. "2GB".
    var limitProvider: () -> Int64 = { 2 * 1024 * 1024 * 1024 }

    init(directory: URL = AppPaths.mediaCache) {
        self.directory = directory
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    func key(for url: String) -> String {
        let digest = Insecure.SHA1.hash(data: Data(url.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    private func scanIfNeeded() {
        guard !didInit else { return }
        didInit = true
        index.removeAll()
        let files = (try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey, .isRegularFileKey]
        )) ?? []
        for file in files {
            let name = file.lastPathComponent
            guard !name.hasSuffix(".part") else { continue }
            let values = try? file.resourceValues(
                forKeys: [.fileSizeKey, .contentModificationDateKey, .isRegularFileKey]
            )
            guard values?.isRegularFile == true else { continue }
            let key = String(name.prefix(40))
            index[key] = Entry(
                name: name,
                size: Int64(values?.fileSize ?? 0),
                at: values?.contentModificationDate ?? .distantPast
            )
        }
    }

    /// Returns the cached file for `url` when present, refreshing its LRU time.
    func lookup(_ url: String) -> URL? {
        scanIfNeeded()
        let key = key(for: url)
        guard var entry = index[key] else { return nil }
        let file = directory.appendingPathComponent(entry.name)
        guard FileManager.default.fileExists(atPath: file.path) else {
            index.removeValue(forKey: key)
            return nil
        }
        let now = Date()
        entry.at = now
        index[key] = entry
        try? FileManager.default.setAttributes([.modificationDate: now], ofItemAtPath: file.path)
        return file
    }

    func partURL(for url: String, ext: String) -> URL {
        directory.appendingPathComponent("\(key(for: url))\(ext).part")
    }

    /// Publishes a fully downloaded `.part` file and evicts down to the limit.
    @discardableResult
    func commit(part: URL, url: String, ext: String) -> URL? {
        scanIfNeeded()
        let key = key(for: url)
        let final = directory.appendingPathComponent("\(key)\(ext)")
        do {
            if FileManager.default.fileExists(atPath: final.path) {
                try FileManager.default.removeItem(at: part)
                return final
            }
            try FileManager.default.moveItem(at: part, to: final)
        } catch {
            try? FileManager.default.removeItem(at: part)
            return nil
        }
        let size = (try? final.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) ?? 0
        index[key] = Entry(name: final.lastPathComponent, size: size, at: Date())
        evict()
        return final
    }

    func discard(part: URL) {
        try? FileManager.default.removeItem(at: part)
    }

    private func evict() {
        let limit = max(0, limitProvider())
        var total = index.values.reduce(Int64(0)) { $0 + $1.size }
        guard total > limit else { return }
        for (key, entry) in index.sorted(by: { $0.value.at < $1.value.at }) {
            if total <= limit { break }
            try? FileManager.default.removeItem(at: directory.appendingPathComponent(entry.name))
            index.removeValue(forKey: key)
            total -= entry.size
        }
    }

    func info() -> Info {
        scanIfNeeded()
        return Info(
            dir: directory.path,
            size: index.values.reduce(0) { $0 + $1.size },
            limit: limitProvider(),
            files: index.count
        )
    }

    @discardableResult
    func clear() -> Info {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: nil
        )) ?? []
        for file in files { try? FileManager.default.removeItem(at: file) }
        index.removeAll()
        didInit = true
        return info()
    }
}
