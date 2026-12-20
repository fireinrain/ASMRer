import Foundation
import Network

// MARK: - Helpers

private enum MediaError: Error {
    case badRequest(String)
    case forbidden(String)
    case upstream
}

private struct ByteRange {
    var start: Int64
    var end: Int64
}

private enum RangeResult {
    case none
    case invalid
    case range(ByteRange)
}

private func parseRange(_ header: String?, size: Int64) -> RangeResult {
    guard let header = header?.trimmingCharacters(in: .whitespaces), !header.isEmpty else {
        return .none
    }
    let pattern = "^bytes=(\\d*)-(\\d*)$"
    guard let regex = try? NSRegularExpression(pattern: pattern),
          let match = regex.firstMatch(in: header, range: NSRange(header.startIndex..., in: header))
    else { return .invalid }
    func group(_ index: Int) -> String? {
        guard let range = Range(match.range(at: index), in: header) else { return nil }
        return String(header[range])
    }
    let first = group(1) ?? ""
    let second = group(2) ?? ""
    var start: Int64
    var end: Int64
    if first.isEmpty {
        guard let suffix = Int64(second) else { return .invalid }
        start = max(0, size - suffix)
        end = size - 1
    } else {
        guard let value = Int64(first) else { return .invalid }
        start = value
        end = second.isEmpty ? size - 1 : min(Int64(second) ?? size - 1, size - 1)
    }
    if start > end || start >= size { return .invalid }
    return .range(ByteRange(start: start, end: end))
}

private enum Mime {
    static let table: [String: String] = [
        "mp3": "audio/mpeg", "wav": "audio/wav", "flac": "audio/flac", "ogg": "audio/ogg",
        "m4a": "audio/mp4", "opus": "audio/opus", "aac": "audio/aac", "wma": "audio/x-ms-wma",
        "mp4": "video/mp4", "webm": "video/webm", "mkv": "video/x-matroska", "mov": "video/quicktime",
        "vtt": "text/vtt; charset=utf-8", "srt": "application/x-subrip; charset=utf-8",
        "lrc": "text/plain; charset=utf-8", "ass": "text/plain; charset=utf-8",
        "ssa": "text/plain; charset=utf-8", "sub": "text/plain; charset=utf-8",
        "txt": "text/plain; charset=utf-8", "json": "application/json; charset=utf-8",
        "pdf": "application/pdf",
        "jpg": "image/jpeg", "jpeg": "image/jpeg", "png": "image/png", "webp": "image/webp",
        "gif": "image/gif",
    ]

    static func forPath(_ path: String) -> String? {
        table[(path as NSString).pathExtension.lowercased()]
    }
}

/// One-shot flag used to resume a continuation exactly once.
final class LockedFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var claimed = false

    func claim() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if claimed { return false }
        claimed = true
        return true
    }
}

private let desktopUserAgent =
    "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 " +
    "(KHTML, like Gecko) Chrome/134.0.0.0 Safari/537.36"

// MARK: - Upstream streaming

/// Bridges a URLSession data task to an async chunk stream with backpressure.
/// Suspends the task when more than 8 MB are buffered and resumes below 2 MB.
private final class UpstreamStream: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let highWater = 8 * 1024 * 1024
    private let lowWater = 2 * 1024 * 1024
    private let lock = NSLock()
    private var session: URLSession!
    private var task: URLSessionDataTask!
    private var response: HTTPURLResponse?
    private var responseContinuation: CheckedContinuation<HTTPURLResponse, Error>?
    private var streamContinuation: AsyncThrowingStream<Data, Error>.Continuation!
    private var pendingBytes = 0
    private var suspended = false
    private var completed = false
    private let request: URLRequest
    private let configuration: URLSessionConfiguration

    init(request: URLRequest, configuration: URLSessionConfiguration) {
        self.request = request
        self.configuration = configuration
    }

    func start() async throws -> (HTTPURLResponse, AsyncThrowingStream<Data, Error>) {
        let stream = AsyncThrowingStream<Data, Error> { continuation in
            self.streamContinuation = continuation
        }
        session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
        task = session.dataTask(with: request)
        task.resume()
        let response = try await withCheckedThrowingContinuation {
            (continuation: CheckedContinuation<HTTPURLResponse, Error>) in
            lock.lock()
            if let stored = self.response {
                lock.unlock()
                continuation.resume(returning: stored)
            } else {
                responseContinuation = continuation
                lock.unlock()
            }
        }
        return (response, stream)
    }

    /// Tells the stream how many bytes the consumer has handled.
    func consumed(_ count: Int) {
        lock.lock()
        defer { lock.unlock() }
        pendingBytes = max(0, pendingBytes - count)
        if suspended, pendingBytes < lowWater, !completed {
            suspended = false
            task.resume()
        }
    }

    func cancel() {
        lock.lock()
        let wasSuspended = suspended
        suspended = false
        lock.unlock()
        if wasSuspended { task.resume() }
        task.cancel()
        streamContinuation.finish()
    }

    func urlSession(
        _ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        lock.lock()
        self.response = response as? HTTPURLResponse
        let continuation = responseContinuation
        responseContinuation = nil
        lock.unlock()
        if let http = response as? HTTPURLResponse { continuation?.resume(returning: http) }
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        lock.lock()
        pendingBytes += data.count
        if pendingBytes > highWater, !suspended, !completed {
            suspended = true
            task.suspend()
        }
        lock.unlock()
        streamContinuation.yield(data)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        lock.lock()
        completed = true
        let continuation = responseContinuation
        responseContinuation = nil
        lock.unlock()
        if let error {
            continuation?.resume(throwing: error)
            streamContinuation.finish(throwing: error)
        } else {
            continuation?.resume(throwing: URLError(.unknown))
            streamContinuation.finish()
        }
        session.finishTasksAndInvalidate()
    }
}

// MARK: - Image memory cache

private final class ImageMemoryCache {
    private struct Entry {
        var data: Data
        var contentType: String
        var at: Date
    }

    private let lock = NSLock()
    private var entries: [String: Entry] = [:]
    private let maxImages = 140
    private let ttl: TimeInterval = 30 * 60

    func get(_ key: String) -> (Data, String)? {
        lock.lock()
        defer { lock.unlock() }
        guard var entry = entries[key], Date().timeIntervalSince(entry.at) < ttl else {
            return nil
        }
        entry.at = Date()
        entries.removeValue(forKey: key)
        entries[key] = entry
        return (entry.data, entry.contentType)
    }

    func put(_ key: String, data: Data, contentType: String) {
        lock.lock()
        defer { lock.unlock() }
        entries[key] = Entry(data: data, contentType: contentType, at: Date())
        while entries.count > maxImages, let oldest = entries.min(by: { $0.value.at < $1.value.at }) {
            entries.removeValue(forKey: oldest.key)
        }
    }

    func clear() {
        lock.lock()
        entries.removeAll()
        lock.unlock()
    }
}

// MARK: - Media server

/// Local loopback HTTP proxy for remote media, mirroring `src/mediaServer.ts`.
/// Every request must carry the per-session token; only asmr.one hosts and files
/// inside the download directory are reachable.
final class MediaServer {
    let token: String
    let cache: MediaCache = MediaCache()
    private let images = ImageMemoryCache()
    private let queue = DispatchQueue(label: "lisentme.media.listener")
    private var listener: NWListener?
    private(set) var port: UInt16 = 0
    private let http = HTTPClient()
    private var proxy: String?

    var downloadDirProvider: () -> String = { "" }
    var authTokenProvider: () -> String? = { nil }
    var backgroundImageProvider: () -> String = { "" }
    var apiBaseUrlProvider: () -> String = { "https://api.asmr-200.com/api/" }
    var builtinBackgroundsDir: URL?

    init() {
        token = (0..<24).map { _ in String(format: "%02x", UInt8.random(in: 0...255)) }.joined()
        cache.limitProvider = { 2 * 1024 * 1024 * 1024 }
    }

    func configure(proxy: String?, timeout: TimeInterval, cacheLimit: Int64) {
        self.proxy = proxy
        http.configure(proxy: proxy, timeout: timeout)
        cache.limitProvider = { cacheLimit }
    }

    var baseUrl: String { port == 0 ? "" : "http://127.0.0.1:\(port)" }

    // MARK: URL factories

    func streamUrl(_ remote: String) -> String {
        guard !remote.isEmpty else { return "" }
        return "\(baseUrl)/stream?token=\(token)&u=\(Self.escape(remote))"
    }

    func imageUrl(_ remote: String) -> String {
        guard !remote.isEmpty else { return "" }
        return "\(baseUrl)/image?token=\(token)&u=\(Self.escape(remote))"
    }

    func localUrl(_ path: String) -> String {
        guard !path.isEmpty else { return "" }
        return "\(baseUrl)/local?token=\(token)&p=\(Self.escape(path))"
    }

    func backgroundUrl(name: String?) -> String {
        if let name, !name.isEmpty {
            return "\(baseUrl)/background?token=\(token)&name=\(Self.escape(name))"
        }
        return "\(baseUrl)/background?token=\(token)"
    }

    static func escape(_ value: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-_.!~*'()")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }

    // MARK: Lifecycle

    func start() async throws {
        guard listener == nil else { return }
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = NWEndpoint.hostPort(host: .ipv4(.loopback), port: .any)
        let listener = try NWListener(using: parameters)
        self.listener = listener
        listener.newConnectionHandler = { [weak self] connection in
            self?.accept(connection)
        }
        let flag = LockedFlag()
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            listener.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    if flag.claim() { continuation.resume() }
                case let .failed(error):
                    if flag.claim() { continuation.resume(throwing: error) }
                default:
                    break
                }
            }
            listener.start(queue: queue)
        }
        port = listener.port?.rawValue ?? 0
    }

    func stop() {
        listener?.cancel()
        listener = nil
        port = 0
        images.clear()
    }

    // MARK: Connection handling

    private func accept(_ connection: NWConnection) {
        let context = ConnectionContext(connection: connection)
        connection.stateUpdateHandler = { state in
            switch state {
            case .failed, .cancelled:
                context.cancel()
            default:
                break
            }
        }
        connection.start(queue: DispatchQueue(label: "lisentme.media.conn"))
        receive(context)
    }

    private final class ConnectionContext: @unchecked Sendable {
        let connection: NWConnection
        var buffer = Data()
        var cancelled = false
        var stream: UpstreamStream?
        private let lock = NSLock()

        init(connection: NWConnection) { self.connection = connection }

        func cancel() {
            lock.lock()
            cancelled = true
            let stream = self.stream
            self.stream = nil
            lock.unlock()
            stream?.cancel()
            connection.cancel()
        }

        func isCancelled() -> Bool {
            lock.lock()
            defer { lock.unlock() }
            return cancelled
        }

        func set(stream: UpstreamStream?) {
            lock.lock()
            self.stream = stream
            lock.unlock()
        }
    }

    private func receive(_ context: ConnectionContext) {
        context.connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) {
            [weak self] data, _, isComplete, error in
            guard let self else { return }
            if let data { context.buffer.append(data) }
            if let headerEnd = context.buffer.range(of: Data("\r\n\r\n".utf8)) {
                let head = context.buffer[..<headerEnd.lowerBound]
                context.buffer.removeAll()
                if let request = RequestHead(data: Data(head)) {
                    Task { await self.handle(context, request) }
                } else {
                    self.respond(context, status: 400, reason: "Bad Request", body: Data("bad request".utf8))
                }
                return
            }
            if isComplete || error != nil {
                context.connection.cancel()
                return
            }
            self.receive(context)
        }
    }

    private struct RequestHead {
        var method: String
        var target: String
        var headers: [String: String]

        init?(data: Data) {
            guard let text = String(data: data, encoding: .utf8) else { return nil }
            let lines = text.components(separatedBy: "\r\n")
            guard let first = lines.first else { return nil }
            let parts = first.split(separator: " ")
            guard parts.count >= 2 else { return nil }
            method = String(parts[0]).uppercased()
            target = String(parts[1])
            headers = [:]
            for line in lines.dropFirst() {
                guard let colon = line.firstIndex(of: ":") else { continue }
                let key = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
                let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                headers[key] = value
            }
        }
    }

    // MARK: Response helpers

    private func send(_ context: ConnectionContext, _ data: Data) async -> Bool {
        if context.isCancelled() { return false }
        return await withCheckedContinuation { continuation in
            context.connection.send(content: data, completion: .contentProcessed { error in
                continuation.resume(returning: error == nil)
            })
        }
    }

    private func head(
        status: Int, reason: String, headers: [String: String], contentLength: Int64?
    ) -> Data {
        var text = "HTTP/1.1 \(status) \(reason)\r\n"
        var all = headers
        all["Access-Control-Allow-Origin"] = "*"
        all["Cross-Origin-Resource-Policy"] = "cross-origin"
        if let contentLength { all["Content-Length"] = String(contentLength) }
        all["Connection"] = "close"
        for (key, value) in all { text += "\(key): \(value)\r\n" }
        text += "\r\n"
        return Data(text.utf8)
    }

    private func respond(
        _ context: ConnectionContext, status: Int, reason: String,
        headers: [String: String] = [:], body: Data?
    ) {
        var head = self.head(
            status: status, reason: reason, headers: headers,
            contentLength: body.map { Int64($0.count) }
        )
        if let body { head.append(body) }
        context.connection.send(content: head, completion: .contentProcessed { _ in
            context.connection.cancel()
        })
    }

    // MARK: Dispatch

    private func handle(_ context: ConnectionContext, _ request: RequestHead) async {
        if request.method == "OPTIONS" {
            respond(
                context, status: 204, reason: "No Content",
                headers: [
                    "Access-Control-Allow-Methods": "GET, HEAD, OPTIONS",
                    "Access-Control-Allow-Headers":
                        "Range, If-Range, If-None-Match, If-Modified-Since, Content-Type",
                    "Access-Control-Expose-Headers": "Content-Length, Content-Range, Accept-Ranges",
                ],
                body: nil
            )
            return
        }
        guard let components = URLComponents(string: "http://127.0.0.1" + request.target) else {
            respond(context, status: 400, reason: "Bad Request", body: Data("bad request".utf8))
            return
        }
        let path = components.path
        let query = Dictionary(
            (components.queryItems ?? []).compactMap { item in
                item.value.map { (item.name, $0) }
            },
            uniquingKeysWith: { first, _ in first }
        )
        if path == "/health" {
            respond(
                context, status: 200, reason: "OK",
                headers: ["Content-Type": "application/json"],
                body: Data("{\"ok\":true,\"version\":1}".utf8)
            )
            return
        }
        guard query["token"] == token else {
            respond(context, status: 403, reason: "Forbidden", body: Data("forbidden".utf8))
            return
        }
        let headOnly = request.method == "HEAD"
        switch path {
        case "/local":
            await serveLocal(context, path: query["p"] ?? "", range: request.headers["range"], headOnly: headOnly)
        case "/background":
            await serveBackground(context, name: query["name"], range: request.headers["range"], headOnly: headOnly)
        case "/stream":
            guard let url = query["u"] else {
                respond(context, status: 400, reason: "Bad Request", body: Data("missing url".utf8))
                return
            }
            await proxyStream(context, target: url, range: request.headers["range"],
                              ifRange: request.headers["if-range"],
                              ifNoneMatch: request.headers["if-none-match"],
                              ifModifiedSince: request.headers["if-modified-since"],
                              headOnly: headOnly)
        case "/image":
            guard let url = query["u"] else {
                respond(context, status: 400, reason: "Bad Request", body: Data("missing url".utf8))
                return
            }
            await proxyImage(context, target: url, headOnly: headOnly)
        default:
            respond(context, status: 404, reason: "Not Found", body: Data("not found".utf8))
        }
    }

    // MARK: Path safety

    private func isSafeRemoteUrl(_ value: String) -> Bool {
        guard let url = URL(string: value), let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https", let host = url.host?.lowercased()
        else { return false }
        if host == "localhost" || host.hasSuffix(".localhost") || host == "::1" { return false }
        if host.hasPrefix("fc") || host.hasPrefix("fd") || host.hasPrefix("fe80") { return false }
        let parts = host.split(separator: ".").compactMap { Int($0) }
        if parts.count == 4 {
            let (a, b) = (parts[0], parts[1])
            if a == 0 || a == 10 || a == 127 || a == 169 && b == 254 { return false }
            if a == 172 && (16...31).contains(b) { return false }
            if a == 192 && b == 168 { return false }
            if a == 100 && (64...127).contains(b) { return false }
        }
        return true
    }

    private func trustedHost(_ value: String) -> Bool {
        guard let host = URL(string: value)?.host?.lowercased() else { return false }
        var suffixes: [String] = ["asmr.one", "asmr-200.com", "asmr-300.com", "asmr-400.com", "kiko-play-niptan.one"]
        if let apiHost = URL(string: apiBaseUrlProvider())?.host?.lowercased(), !apiHost.isEmpty {
            suffixes.append(apiHost)
        }
        return suffixes.contains { host == $0 || host.hasSuffix("." + $0) }
    }

    private func validated(_ value: String) throws -> URL {
        guard isSafeRemoteUrl(value), let url = URL(string: value) else {
            throw MediaError.badRequest("invalid url")
        }
        guard trustedHost(value) else { throw MediaError.forbidden("untrusted host") }
        return url
    }

    // MARK: File serving

    private func serveFile(
        _ context: ConnectionContext, path: String, range: String?, headOnly: Bool,
        extraHeaders: [String: String] = [:]
    ) async {
        let fileManager = FileManager.default
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: path, isDirectory: &isDirectory), !isDirectory.boolValue,
              let size = (try? fileManager.attributesOfItem(atPath: path)[.size]) as? Int64
        else {
            respond(context, status: 404, reason: "Not Found", body: Data("not found".utf8))
            return
        }
        guard let mime = Mime.forPath(path) else {
            respond(
                context, status: 403, reason: "Forbidden",
                body: Data("unsupported file type".utf8)
            )
            return
        }
        var headers = extraHeaders
        headers["Content-Type"] = mime
        headers["Accept-Ranges"] = "bytes"
        headers["Cache-Control"] = headers["Cache-Control"] ?? "no-cache"

        var start: Int64 = 0
        var end: Int64 = size - 1
        var status = 200
        var reason = "OK"
        switch parseRange(range, size: size) {
        case .none:
            break
        case .invalid:
            respond(
                context, status: 416, reason: "Range Not Satisfiable",
                headers: ["Content-Range": "bytes */\(size)"], body: nil
            )
            return
        case let .range(value):
            start = value.start
            end = value.end
            status = 206
            reason = "Partial Content"
            headers["Content-Range"] = "bytes \(start)-\(end)/\(size)"
        }
        let length = end - start + 1
        let head = self.head(status: status, reason: reason, headers: headers, contentLength: length)
        guard await send(context, head) else { return }
        if headOnly || length == 0 { context.connection.cancel(); return }
        guard let handle = FileHandle(forReadingAtPath: path) else {
            context.connection.cancel()
            return
        }
        defer { try? handle.close() }
        do {
            try handle.seek(toOffset: UInt64(start))
            var remaining = length
            while remaining > 0 {
                let chunk = try handle.read(upToCount: min(Int(remaining), 128 * 1024)) ?? Data()
                if chunk.isEmpty { break }
                remaining -= Int64(chunk.count)
                if !(await send(context, chunk)) { break }
            }
        } catch {
            // Client went away or the file changed; nothing else to do.
        }
        context.connection.cancel()
    }

    private func serveLocal(
        _ context: ConnectionContext, path: String, range: String?, headOnly: Bool
    ) async {
        let root = (downloadDirProvider() as NSString).standardizingPath
        let resolved = (path as NSString).standardizingPath
        guard !root.isEmpty, !resolved.isEmpty, resolved != root else {
            respond(context, status: 403, reason: "Forbidden", body: Data("forbidden path".utf8))
            return
        }
        let prefix = root.hasSuffix("/") ? root : root + "/"
        guard resolved.hasPrefix(prefix) else {
            respond(context, status: 403, reason: "Forbidden", body: Data("forbidden path".utf8))
            return
        }
        await serveFile(context, path: resolved, range: range, headOnly: headOnly)
    }

    private func serveBackground(
        _ context: ConnectionContext, name: String?, range: String?, headOnly: Bool
    ) async {
        if let name {
            let safe = (name as NSString).lastPathComponent
            guard safe == name, let dir = builtinBackgroundsDir else {
                respond(context, status: 403, reason: "Forbidden", body: Data("forbidden path".utf8))
                return
            }
            await serveFile(context, path: dir.appendingPathComponent(safe).path, range: range, headOnly: headOnly)
            return
        }
        let path = backgroundImageProvider()
        guard !path.isEmpty else {
            respond(context, status: 404, reason: "Not Found", body: Data("not found".utf8))
            return
        }
        await serveFile(context, path: path, range: range, headOnly: headOnly)
    }

    // MARK: Image proxy

    private func proxyImage(_ context: ConnectionContext, target: String, headOnly: Bool) async {
        guard let url = try? validated(target) else {
            respond(context, status: 400, reason: "Bad Request", body: Data("invalid url".utf8))
            return
        }
        let key = target
        if let (data, contentType) = images.get(key) {
            respond(
                context, status: 200, reason: "OK",
                headers: ["Content-Type": contentType, "Cache-Control": "public, max-age=3600"],
                body: headOnly ? nil : data
            )
            return
        }
        var headers = [
            "User-Agent": desktopUserAgent,
            "Referer": "https://asmr.one/",
            "Accept": "image/avif,image/webp,image/apng,image/*,*/*;q=0.8",
        ]
        if let token = authTokenProvider(), !token.isEmpty,
           url.host?.lowercased().contains("asmr") == true {
            headers["Authorization"] = "Bearer \(token)"
        }
        do {
            let (data, response) = try await http.raw(url: url, headers: headers)
            let contentType = response.value(forHTTPHeaderField: "Content-Type") ?? "image/jpeg"
            images.put(key, data: data, contentType: contentType)
            respond(
                context, status: 200, reason: "OK",
                headers: ["Content-Type": contentType, "Cache-Control": "public, max-age=3600"],
                body: headOnly ? nil : data
            )
        } catch {
            respond(context, status: 502, reason: "Bad Gateway", body: Data("upstream error".utf8))
        }
    }

    // MARK: Stream proxy

    private func proxyStream(
        _ context: ConnectionContext, target: String, range: String?, ifRange: String?,
        ifNoneMatch: String?, ifModifiedSince: String?, headOnly: Bool
    ) async {
        guard let url = try? validated(target) else {
            respond(context, status: 400, reason: "Bad Request", body: Data("invalid url".utf8))
            return
        }
        if let cached = cache.lookup(target) {
            await serveFile(context, path: cached.path, range: range, headOnly: headOnly)
            return
        }
        var request = URLRequest(url: url)
        request.httpMethod = headOnly ? "HEAD" : "GET"
        request.setValue(desktopUserAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("https://asmr.one/", forHTTPHeaderField: "Referer")
        request.setValue("*/*", forHTTPHeaderField: "Accept")
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        if let range { request.setValue(range, forHTTPHeaderField: "Range") }
        if let ifRange { request.setValue(ifRange, forHTTPHeaderField: "If-Range") }
        if let ifNoneMatch { request.setValue(ifNoneMatch, forHTTPHeaderField: "If-None-Match") }
        if let ifModifiedSince { request.setValue(ifModifiedSince, forHTTPHeaderField: "If-Modified-Since") }
        if let token = authTokenProvider(), !token.isEmpty,
           url.host?.lowercased().hasSuffix("asmr-200.com") == true {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }

        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 60
        configuration.timeoutIntervalForResource = 3600
        if let proxy, let parsed = ProxyAddress(proxy) {
            configuration.connectionProxyDictionary = parsed.proxyDictionary
        } else {
            configuration.connectionProxyDictionary = [:]
        }

        var started: (upstream: UpstreamStream, response: HTTPURLResponse, stream: AsyncThrowingStream<Data, Error>)?
        var lastError: Error?
        // Retry once when the upstream connection fails before any bytes
        // reach the client, mirroring the original media server.
        for attempt in 0..<2 {
            let upstream = UpstreamStream(request: request, configuration: configuration)
            context.set(stream: upstream)
            do {
                let (response, stream) = try await upstream.start()
                started = (upstream, response, stream)
                break
            } catch {
                lastError = error
                if context.isCancelled() { return }
                if attempt == 0 {
                    try? await Task.sleep(nanoseconds: 400_000_000)
                }
            }
        }
        guard let started else {
            let detail = "upstream error: \(lastError?.localizedDescription ?? "unavailable")"
            respond(context, status: 502, reason: "Bad Gateway", body: Data(detail.utf8))
            return
        }
        let upstream = started.upstream
        let response = started.response
        let stream = started.stream

        let status = response.statusCode
        if status == 304 || status == 416 {
            var headers: [String: String] = [:]
            for key in ["etag", "last-modified", "cache-control", "content-range"] {
                if let value = response.value(forHTTPHeaderField: key) { headers[key] = value }
            }
            respond(context, status: status, reason: status == 304 ? "Not Modified" : "Range Not Satisfiable",
                    headers: headers, body: nil)
            upstream.cancel()
            return
        }

        var headers: [String: String] = [:]
        for key in ["content-type", "content-length", "content-range", "accept-ranges",
                    "etag", "last-modified", "cache-control", "content-disposition"] {
            if let value = response.value(forHTTPHeaderField: key) { headers[key] = value }
        }
        let length = response.value(forHTTPHeaderField: "Content-Length").flatMap(Int64.init)
        let head = self.head(
            status: status, reason: status == 206 ? "Partial Content" : "OK",
            headers: headers, contentLength: length
        )
        guard await send(context, head) else {
            upstream.cancel()
            return
        }
        if headOnly {
            upstream.cancel()
            context.connection.cancel()
            return
        }

        // Disk cache: only complete audio responses.
        var cachePart: URL?
        var cacheHandle: FileHandle?
        var cacheTotal: Int64 = 0
        var cacheWritten: Int64 = 0
        let ext = "." + (url.path as NSString).pathExtension.lowercased()
        let audioExtensions: Set<String> = ["mp3", "wav", "flac", "ogg", "m4a", "opus", "aac", "wma"]
        if audioExtensions.contains((url.path as NSString).pathExtension.lowercased()) {
            if status == 200, let length, length > 0 {
                cacheTotal = length
            } else if let contentRange = response.value(forHTTPHeaderField: "Content-Range"),
                      let match = contentRange.range(of: #"^bytes 0-(\d+)/(\d+)$"#, options: .regularExpression) {
                let text = String(contentRange[match])
                let numbers = text.split(whereSeparator: { !$0.isNumber }).compactMap { Int64($0) }
                if numbers.count == 2, numbers[0] + 1 == numbers[1] { cacheTotal = numbers[1] }
            }
            if cacheTotal > 0 {
                let part = cache.partURL(for: target, ext: ext)
                FileManager.default.createFile(atPath: part.path, contents: nil)
                cachePart = part
                cacheHandle = try? FileHandle(forWritingTo: part)
            }
        }

        do {
            for try await chunk in stream {
                if context.isCancelled() { break }
                if !(await send(context, chunk)) { break }
                upstream.consumed(chunk.count)
                if let cacheHandle {
                    try? cacheHandle.write(contentsOf: chunk)
                    cacheWritten += Int64(chunk.count)
                }
            }
        } catch {
            // Upstream failed mid-stream; the client connection is closed below.
        }

        if let cacheHandle {
            try? cacheHandle.close()
            if cacheWritten > 0, cacheWritten == cacheTotal, let cachePart {
                cache.commit(part: cachePart, url: target, ext: ext)
            } else if let cachePart {
                cache.discard(part: cachePart)
            }
        }
        upstream.cancel()
        context.connection.cancel()
    }
}

private extension NSString {
    func pathRelativeTo(_ root: String) -> String {
        let rootComponents = (root as NSString).pathComponents
        let components = pathComponents
        guard components.starts(with: rootComponents) else { return ".." }
        return components.dropFirst(rootComponents.count).joined(separator: "/")
    }
}
