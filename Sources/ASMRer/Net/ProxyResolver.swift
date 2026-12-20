import Foundation

// MARK: - Types

struct ProxyCandidateInfo: Identifiable, Sendable {
    var url: String
    var kind: ProxySource
    var origin: String
    var ok: Bool
    var latency: Double
    var status: Int?
    var error: String?

    var id: String { "\(kind.rawValue)|\(url)|\(origin)" }
}

struct ProxyResolution: Sendable {
    var mode: ProxyMode
    var effective: String
    var source: ProxySource
    var candidates: [ProxyCandidateInfo]
    var error: String?
    var resolvedAt: Double
}

struct ApiMirrorProbe: Identifiable, Sendable {
    var mirror: ApiMirror
    var ok: Bool
    var latency: Double
    var error: String?

    var id: ApiMirrorId { mirror.id }
}

struct ProxyCandidateSource {
    var url: String
    var origin: String
}

// MARK: - Normalization

enum ProxyNormalizer {
    static func normalize(_ value: String?) -> String {
        var text = (value ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return "" }
        if !text.contains("://") { text = "http://" + text }
        if text.hasPrefix("socks://") { text = "socks5h://" + text.dropFirst("socks://".count) }
        if text.hasPrefix("socks5://") { text = "socks5h://" + text.dropFirst("socks5://".count) }
        if text.hasPrefix("socks4://") { text = "socks4a://" + text.dropFirst("socks4://".count) }
        return text
    }
}

// MARK: - System proxy detection

/// Detects environment / macOS system proxies, mirroring the original order:
/// environment variables first, then the platform settings (`scutil --proxy`).
enum SystemProxyDetector {
    static let cacheTTL: TimeInterval = 15
    private static var cached: (sources: [ProxyCandidateSource], at: Date)?

    static func detect(force: Bool) -> [ProxyCandidateSource] {
        if !force, let cached, Date().timeIntervalSince(cached.at) < cacheTTL {
            return cached.sources
        }
        var sources: [ProxyCandidateSource] = []
        sources.append(contentsOf: environmentProxies())
        sources.append(contentsOf: macSystemProxies())
        var seen = Set<String>()
        let unique = sources.filter { candidate in
            let url = ProxyNormalizer.normalize(candidate.url)
            guard !url.isEmpty, !seen.contains(url) else { return false }
            seen.insert(url)
            return true
        }
        cached = (unique, Date())
        return unique
    }

    private static func environmentProxies() -> [ProxyCandidateSource] {
        let env = ProcessInfo.processInfo.environment
        let keys = ["HTTPS_PROXY", "https_proxy", "HTTP_PROXY", "http_proxy", "ALL_PROXY", "all_proxy"]
        return keys.compactMap { key in
            guard let value = env[key], !value.trimmingCharacters(in: .whitespaces).isEmpty else {
                return nil
            }
            return ProxyCandidateSource(url: value, origin: "环境变量 \(key)")
        }
    }

    /// Parses `scutil --proxy` output on macOS.
    private static func macSystemProxies() -> [ProxyCandidateSource] {
        guard let output = run("/usr/sbin/scutil", ["--proxy"]) else { return [] }
        var values: [String: String] = [:]
        for line in output.split(separator: "\n") {
            let parts = line.split(separator: ":", maxSplits: 1).map {
                $0.trimmingCharacters(in: .whitespaces)
            }
            guard parts.count == 2 else { continue }
            values[parts[0]] = parts[1]
        }
        var sources: [ProxyCandidateSource] = []
        if values["HTTPEnable"] == "1", let host = values["HTTPProxy"], let port = values["HTTPPort"] {
            sources.append(.init(url: "http://\(host):\(port)", origin: "macOS 系统设置（HTTP）"))
        }
        if values["HTTPSEnable"] == "1", let host = values["HTTPSProxy"], let port = values["HTTPSPort"] {
            sources.append(.init(url: "http://\(host):\(port)", origin: "macOS 系统设置（HTTPS）"))
        }
        if values["SOCKSEnable"] == "1", let host = values["SOCKSProxy"], let port = values["SOCKSPort"] {
            sources.append(.init(url: "socks5h://\(host):\(port)", origin: "macOS 系统设置（SOCKS）"))
        }
        return sources
    }

    static func run(_ path: String, _ arguments: [String]) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()
        do {
            try process.run()
            process.waitUntilExit()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            return String(data: data, encoding: .utf8)
        } catch {
            return nil
        }
    }
}

// MARK: - Resolver

/// Chooses the effective proxy by probing candidates in priority order.
@MainActor
final class ProxyResolver {
    var mode: ProxyMode = .auto
    var customProxy = ""
    var forceCustomProxy = false
    var apiBaseUrl = "https://api.asmr-200.com/api/"
    var requestTimeout: TimeInterval = 30
    var onResolved: ((ProxyResolution) -> Void)?

    private(set) var resolution: ProxyResolution?
    private var inflight: Task<ProxyResolution, Never>?
    private var lastFailureRefresh: Date?
    private static let failureRefreshInterval: TimeInterval = 30

    var effectiveProxy: String? {
        guard let resolution, resolution.source != .direct else { return nil }
        return resolution.effective.isEmpty ? nil : resolution.effective
    }

    private var probeURL: URL? {
        let base = apiBaseUrl.hasSuffix("/") ? apiBaseUrl : apiBaseUrl + "/"
        var components = URLComponents(string: base + "works")
        components?.queryItems = [
            URLQueryItem(name: "page", value: "1"),
            URLQueryItem(name: "pageSize", value: "1"),
        ]
        return components?.url
    }

    func refresh(forceDetection: Bool = false, probeAll: Bool = false) async -> ProxyResolution {
        if let inflight { return await inflight.value }
        let task = Task { await self.resolve(forceDetection: forceDetection, probeAll: probeAll) }
        inflight = task
        let result = await task.value
        inflight = nil
        resolution = result
        onResolved?(result)
        return result
    }

    func noteRequestFailure() {
        if let lastFailureRefresh,
           Date().timeIntervalSince(lastFailureRefresh) < Self.failureRefreshInterval {
            return
        }
        lastFailureRefresh = Date()
        Task { _ = await refresh(forceDetection: true) }
    }

    private func resolve(forceDetection: Bool, probeAll: Bool) async -> ProxyResolution {
        var candidates: [(url: String, kind: ProxySource, origin: String)] = []
        let system = SystemProxyDetector.detect(force: forceDetection)
        let custom = ProxyNormalizer.normalize(customProxy)
        let useSystem = !(forceCustomProxy && !custom.isEmpty)

        switch mode {
        case .auto:
            if useSystem { candidates += system.map { ($0.url, .system, $0.origin) } }
            if !custom.isEmpty { candidates.append((custom, .custom, "自定义代理")) }
        case .system:
            candidates += system.map { ($0.url, .system, $0.origin) }
        case .custom:
            if !custom.isEmpty { candidates.append((custom, .custom, "自定义代理")) }
        case .direct:
            break
        }
        candidates.append(("", .direct, "直连"))

        var seen = Set<String>()
        candidates = candidates.filter { candidate in
            let url = ProxyNormalizer.normalize(candidate.url)
            guard !seen.contains(url) else { return false }
            seen.insert(url)
            return true
        }

        var infos: [ProxyCandidateInfo] = []
        let probeTimeout = min(5, max(2.5, requestTimeout))
        var winner: (url: String, kind: ProxySource, origin: String)?

        if probeAll {
            let target = probeURL
            infos = await withTaskGroup(of: ProxyCandidateInfo.self) { group in
                for candidate in candidates {
                    group.addTask { await Self.probe(candidate: candidate, url: target, timeout: probeTimeout) }
                }
                var results: [ProxyCandidateInfo] = []
                for await result in group { results.append(result) }
                return results.sorted { lhs, rhs in
                    let order = candidates.map(\.url)
                    return (order.firstIndex(of: lhs.url) ?? 0) < (order.firstIndex(of: rhs.url) ?? 0)
                }
            }
            winner = candidates.first { candidate in
                infos.first { $0.url == ProxyNormalizer.normalize(candidate.url) && $0.ok } != nil
            }.map { ($0.url, $0.kind, $0.origin) }
        } else {
            for candidate in candidates {
                let info = await Self.probe(candidate: candidate, url: probeURL, timeout: probeTimeout)
                infos.append(info)
                if info.ok {
                    winner = candidate
                    break
                }
            }
        }

        let resolvedAt = Date().timeIntervalSince1970 * 1000
        if let winner {
            return ProxyResolution(
                mode: mode,
                effective: winner.kind == .direct ? "" : ProxyNormalizer.normalize(winner.url),
                source: winner.kind,
                candidates: infos,
                error: nil,
                resolvedAt: resolvedAt
            )
        }
        let detail = infos
            .filter { $0.url.isEmpty == false || $0.kind == .direct }
            .map { "\($0.origin)（\($0.error ?? "不可用")）" }
            .joined(separator: "；")
        return ProxyResolution(
            mode: mode,
            effective: "",
            source: .direct,
            candidates: infos,
            error: detail.isEmpty ? "没有可用的代理候选" : "所有候选代理均不可用：\(detail)",
            resolvedAt: resolvedAt
        )
    }

    private static func probe(
        candidate: (url: String, kind: ProxySource, origin: String),
        url: URL?,
        timeout: TimeInterval
    ) async -> ProxyCandidateInfo {
        guard let url else {
            return ProxyCandidateInfo(
                url: candidate.url, kind: candidate.kind, origin: candidate.origin,
                ok: false, latency: 0, status: nil, error: "无效的 API 地址"
            )
        }
        let client = HTTPClient()
        let proxy = candidate.kind == .direct ? nil : ProxyNormalizer.normalize(candidate.url)
        client.configure(proxy: proxy, timeout: timeout)
        let result = await client.probe(url: url, timeout: timeout)
        return ProxyCandidateInfo(
            url: candidate.url,
            kind: candidate.kind,
            origin: candidate.origin,
            ok: result.ok,
            latency: result.latency,
            status: result.status,
            error: result.error
        )
    }

    // MARK: API mirrors

    /// Probes every built-in API mirror and returns them sorted by latency.
    func probeApiMirrors(timeout: TimeInterval = 5) async -> [ApiMirrorProbe] {
        let proxy = effectiveProxy
        var probes: [ApiMirrorProbe] = []
        await withTaskGroup(of: ApiMirrorProbe.self) { group in
            for mirror in ApiMirror.builtIn {
                group.addTask {
                    guard var components = URLComponents(string: mirror.url + "works") else {
                        return ApiMirrorProbe(mirror: mirror, ok: false, latency: 0, error: "无效地址")
                    }
                    components.queryItems = [
                        URLQueryItem(name: "page", value: "1"),
                        URLQueryItem(name: "pageSize", value: "1"),
                    ]
                    guard let url = components.url else {
                        return ApiMirrorProbe(mirror: mirror, ok: false, latency: 0, error: "无效地址")
                    }
                    let client = HTTPClient()
                    client.configure(proxy: proxy, timeout: timeout)
                    let result = await client.probe(url: url, timeout: timeout)
                    return ApiMirrorProbe(
                        mirror: mirror, ok: result.ok, latency: result.latency, error: result.error
                    )
                }
            }
            for await probe in group { probes.append(probe) }
        }
        return probes.sorted { lhs, rhs in
            if lhs.ok != rhs.ok { return lhs.ok }
            return lhs.latency < rhs.latency
        }
    }
}
