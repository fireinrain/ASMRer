import Foundation
@testable import Lisentme

/// Shared helpers for the live interface tests.
enum TestSupport {
    static let apiBase = "https://api.asmr-200.com/api/"
    /// Known public work with audio, text, image and subtitle resources.
    static let workId = 1430646

    /// First system / environment proxy, if any. The API is unreachable
    /// directly on many networks, so tests use the same proxy the app would.
    static let proxy: String? = SystemProxyDetector.detect(force: true).first?.url

    static func makeClient(token: String? = nil, timeout: TimeInterval = 30) -> APIClient {
        let api = APIClient(http: HTTPClient())
        api.configure(baseUrl: apiBase, token: token, proxy: proxy, timeout: timeout)
        return api
    }

    static func guestToken(_ api: APIClient) async throws -> String {
        let result = try await api.login(name: "guest", password: "guest")
        api.token = result.token
        return result.token
    }

    struct Response {
        var status: Int
        var headers: [String: String]
        var body: Data

        func header(_ name: String) -> String? { headers[name.lowercased()] }
        var text: String { String(decoding: body, as: UTF8.self) }
    }

    /// Plain HTTP request, deliberately bypassing any system proxy
    /// (used for the loopback media server).
    static func fetch(
        _ url: String, method: String = "GET", headers: [String: String] = [:]
    ) async throws -> Response {
        var request = URLRequest(url: URL(string: url)!)
        request.httpMethod = method
        for (key, value) in headers { request.setValue(value, forHTTPHeaderField: key) }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.connectionProxyDictionary = [:]
        configuration.timeoutIntervalForRequest = 90
        let (data, raw) = try await URLSession(configuration: configuration).data(for: request)
        let http = raw as! HTTPURLResponse
        var map: [String: String] = [:]
        for (key, value) in http.allHeaderFields {
            if let key = key as? String, let value = value as? String {
                map[key.lowercased()] = value
            }
        }
        return Response(status: http.statusCode, headers: map, body: data)
    }

    /// Depth-first walk over a raw track tree.
    static func flatten(_ nodes: [RawTrack]) -> [RawTrack] {
        var out: [RawTrack] = []
        for node in nodes {
            out.append(node)
            out += flatten(node.children ?? [])
        }
        return out
    }

    static func temporaryDirectory(_ label: String) throws -> String {
        let path = NSTemporaryDirectory()
            + "lisentme-tests-\(label)-\(UUID().uuidString)"
        try FileManager.default.createDirectory(
            atPath: path, withIntermediateDirectories: true
        )
        return path
    }
}
