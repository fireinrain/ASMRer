import Foundation

enum HTTPError: LocalizedError {
    case status(Int, String?)
    case timeout
    case dns
    case network(String)
    case invalidResponse
    case server(String)
    case cancelled

    var errorDescription: String? {
        switch self {
        case let .status(code, detail):
            let suffix = detail.map { "：\($0.prefix(160))" } ?? ""
            return "请求失败（HTTP \(code)）\(suffix)"
        case .timeout:
            return "请求超时。请检查网络代理设置是否能访问 asmr.one。"
        case .dns:
            return "无法解析 asmr.one 域名。请设置 HTTP / SOCKS5 代理后重试。"
        case let .network(message):
            return message
        case .invalidResponse:
            return "服务器返回了无法识别的响应。"
        case let .server(message):
            return message
        case .cancelled:
            return "请求已取消。"
        }
    }

    var isNetworkFailure: Bool {
        switch self {
        case .timeout, .dns, .network: true
        default: false
        }
    }
}

/// URLSession wrapper with proxy support and asmr.one bearer authentication.
final class HTTPClient {
    private var session: URLSession
    private var proxyKey: String?
    private var timeout: TimeInterval = 30

    var token: String?

    init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 30
        configuration.httpMaximumConnectionsPerHost = 8
        session = URLSession(configuration: configuration)
    }

    /// Rebuilds the session when the proxy or timeout changes.
    func configure(proxy: String?, timeout seconds: TimeInterval) {
        let key = "\(proxy ?? "")|\(seconds)"
        timeout = seconds
        guard key != proxyKey else { return }
        proxyKey = key
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = seconds
        configuration.httpMaximumConnectionsPerHost = 8
        if let proxy, !proxy.isEmpty, let parsed = ProxyAddress(proxy) {
            configuration.connectionProxyDictionary = parsed.proxyDictionary
        } else {
            // Empty dictionary: never inherit the system proxy.
            configuration.connectionProxyDictionary = [:]
        }
        session.invalidateAndCancel()
        session = URLSession(configuration: configuration)
    }

    func data(
        method: String,
        url: URL,
        headers: [String: String] = [:],
        body: Data? = nil
    ) async throws -> (Data, HTTPURLResponse) {
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = timeout
        request.httpBody = body
        for (key, value) in headers {
            request.setValue(value, forHTTPHeaderField: key)
        }
        // Only replay requests that are safe to repeat: GET/HEAD. A transient
        // failure is retried twice with a short backoff before giving up.
        let attempts = (method == "GET" || method == "HEAD") ? 3 : 1
        var lastError: HTTPError = .invalidResponse
        for attempt in 0..<attempts {
            do {
                let (data, response) = try await session.data(for: request)
                guard let http = response as? HTTPURLResponse else {
                    throw HTTPError.invalidResponse
                }
                if !(200..<300).contains(http.statusCode) {
                    let detail = String(data: data, encoding: .utf8).map(Self.stripHTML)
                    throw HTTPError.status(http.statusCode, detail)
                }
                return (data, http)
            } catch let error as HTTPError {
                lastError = error
                guard attempt + 1 < attempts, Self.isTransient(error) else { throw error }
            } catch let error as URLError {
                switch error.code {
                case .timedOut: lastError = .timeout
                case .cannotFindHost, .dnsLookupFailed: lastError = .dns
                case .cancelled: throw HTTPError.cancelled
                default: lastError = .network(error.localizedDescription)
                }
                guard attempt + 1 < attempts, Self.isTransient(lastError) else {
                    throw lastError
                }
            } catch {
                lastError = .network(error.localizedDescription)
                guard attempt + 1 < attempts else { throw lastError }
            }
            try? await Task.sleep(nanoseconds: UInt64(250_000_000) * UInt64(attempt + 1))
        }
        throw lastError
    }

    private static func isTransient(_ error: HTTPError) -> Bool {
        switch error {
        case .timeout, .dns, .network: return true
        case let .status(code, _): return code >= 500 || code == 429
        case .invalidResponse, .server, .cancelled: return false
        }
    }

    /// Fetches arbitrary bytes (images, audio, subtitles) with auth headers.
    func raw(url: URL, headers: [String: String] = [:]) async throws -> (Data, HTTPURLResponse) {
        try await data(method: "GET", url: url, headers: headers)
    }

    /// Connectivity probe: any HTTP status below 500 proves the host is reachable.
    func probe(url: URL, timeout seconds: TimeInterval) async -> (
        ok: Bool, latency: Double, status: Int?, error: String?
    ) {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = seconds
        let started = Date()
        do {
            let (_, response) = try await session.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode
            let latency = Date().timeIntervalSince(started) * 1000
            return (status.map { $0 < 500 } ?? false, latency, status, nil)
        } catch let error as URLError {
            let latency = Date().timeIntervalSince(started) * 1000
            return (false, latency, nil, error.localizedDescription)
        } catch {
            let latency = Date().timeIntervalSince(started) * 1000
            return (false, latency, nil, error.localizedDescription)
        }
    }

    static func stripHTML(_ text: String) -> String {
        text.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// Parsed proxy URL (`http`, `https`, `socks4`, `socks5`, `socks5h`).
struct ProxyAddress: Equatable {
    var scheme: String
    var host: String
    var port: Int

    init?(_ value: String) {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed.contains("://") ? trimmed : "http://\(trimmed)"),
              let host = url.host, let port = url.port ?? Self.defaultPort(url.scheme)
        else { return nil }
        self.scheme = url.scheme ?? "http"
        self.host = host
        self.port = port
    }

    private static func defaultPort(_ scheme: String?) -> Int? {
        switch scheme {
        case "https": 443
        case "socks4": 1080
        case "socks5", "socks5h": 1080
        default: 80
        }
    }

    var proxyDictionary: [String: Any] {
        switch scheme {
        case "socks4", "socks5", "socks5h":
            return [
                "SOCKSEnable": 1,
                "SOCKSProxy": host,
                "SOCKSPort": port,
            ]
        case "https":
            return [
                "HTTPSEnable": 1,
                "HTTPSProxy": host,
                "HTTPSPort": port,
                "HTTPEnable": 1,
                "HTTPProxy": host,
                "HTTPPort": port,
            ]
        default:
            return [
                "HTTPEnable": 1,
                "HTTPProxy": host,
                "HTTPPort": port,
                "HTTPSEnable": 1,
                "HTTPSProxy": host,
                "HTTPSPort": port,
            ]
        }
    }

    var display: String { "\(scheme)://\(host):\(port)" }
}
