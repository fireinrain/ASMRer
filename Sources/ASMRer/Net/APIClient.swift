import Foundation

/// asmr.one API client, a direct port of the original `src/api.ts`.
final class APIClient {
    private let http: HTTPClient

    var baseUrl = "https://api.asmr-200.com/api/"
    var token: String?
    var onNetworkFailure: (() -> Void)?

    init(http: HTTPClient) {
        self.http = http
    }

    func configure(baseUrl: String, token: String?, proxy: String?, timeout: TimeInterval) {
        self.baseUrl = baseUrl.hasSuffix("/") ? baseUrl : baseUrl + "/"
        self.token = token
        http.token = token
        http.configure(proxy: proxy, timeout: timeout)
    }

    private var authHeaders: [String: String] {
        guard let token, !token.isEmpty else { return [:] }
        return ["Authorization": "Bearer \(token)"]
    }

    private func url(for route: String, query: [String: String]) throws -> URL {
        let full: String
        if route.hasPrefix("http://") || route.hasPrefix("https://") {
            full = route
        } else {
            full = baseUrl + route.drop(while: { $0 == "/" })
        }
        guard var components = URLComponents(string: full) else { throw HTTPError.invalidResponse }
        if !query.isEmpty {
            components.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        }
        guard let url = components.url else { throw HTTPError.invalidResponse }
        return url
    }

    private func requestData(
        _ method: String,
        _ route: String,
        query: [String: String] = [:],
        body: Any? = nil,
        auth: Bool = true
    ) async throws -> Data {
        let target = try url(for: route, query: query)
        var headers: [String: String] = [:]
        if auth { headers.merge(authHeaders) { _, new in new } }
        var payload: Data?
        if let body {
            headers["Content-Type"] = "application/json"
            payload = try JSONSerialization.data(withJSONObject: body)
        }
        do {
            let (data, _) = try await http.data(method: method, url: target, headers: headers, body: payload)
            if let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let error = object["error"] {
                let message = (error as? String) ?? "服务器返回了错误"
                throw HTTPError.server(message)
            }
            return data
        } catch let error as HTTPError {
            if error.isNetworkFailure { onNetworkFailure?() }
            throw error
        }
    }

    private func request<T: Decodable>(
        _ type: T.Type,
        _ method: String,
        _ route: String,
        query: [String: String] = [:],
        body: Any? = nil,
        auth: Bool = true
    ) async throws -> T {
        let data = try await requestData(method, route, query: query, body: body, auth: auth)
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch let error as DecodingError {
            throw HTTPError.server("响应格式不正确：\(Self.describe(error))")
        } catch {
            throw HTTPError.server("响应格式不正确：\(error.localizedDescription)")
        }
    }

    private static func describe(_ error: DecodingError) -> String {
        func path(_ context: DecodingError.Context) -> String {
            context.codingPath.map(\.stringValue).joined(separator: ".")
        }
        switch error {
        case let .keyNotFound(key, context):
            return "缺少字段 \(key.stringValue)（\(path(context))）"
        case let .typeMismatch(type, context):
            return "字段类型不匹配 \(type)（\(path(context))）"
        case let .valueNotFound(type, context):
            return "字段为空 \(type)（\(path(context))）"
        case let .dataCorrupted(context):
            return "数据损坏（\(path(context))）：\(context.debugDescription)"
        @unknown default:
            return error.localizedDescription
        }
    }

    // MARK: - Auth

    func login(name: String, password: String) async throws -> LoginResult {
        let result = try await request(
            LoginResult.self, "POST", "auth/me",
            body: ["name": name, "password": password], auth: false
        )
        return result
    }

    func me() async throws -> ApiUser? {
        struct Wrapper: Decodable { var user: ApiUser? }
        return try await request(Wrapper.self, "GET", "auth/me").user
    }

    func registrationStatus() async throws -> Bool {
        struct Wrapper: Decodable { var reg: Bool? }
        return try await request(Wrapper.self, "GET", "auth/reg", auth: false).reg ?? false
    }

    func register(name: String, password: String, recommenderUuid: String?) async throws -> LoginResult {
        var body: [String: Any] = ["name": name, "password": password]
        if let recommenderUuid, !recommenderUuid.isEmpty { body["recommenderUuid"] = recommenderUuid }
        return try await request(LoginResult.self, "POST", "auth/reg", body: body, auth: false)
    }

    // MARK: - Works

    private func listParams(
        page: Int, pageSize: Int, order: SortOrder, asc: Bool, subtitle: Bool
    ) -> [String: String] {
        [
            "page": String(page),
            "pageSize": String(pageSize),
            "subtitle": subtitle ? "1" : "0",
            "order": order.rawValue,
            "sort": asc ? "asc" : "desc",
        ]
    }

    func listWorks(page: Int, pageSize: Int, order: SortOrder, asc: Bool, subtitle: Bool) async throws -> RawWorkList {
        try await request(
            RawWorkList.self, "GET", "works",
            query: listParams(page: page, pageSize: pageSize, order: order, asc: asc, subtitle: subtitle)
        )
    }

    func popular(page: Int, subtitle: Bool) async throws -> RawWorkList {
        try await request(
            RawWorkList.self, "POST", "recommender/popular",
            body: [
                "keyword": " ",
                "page": page,
                "subtitle": subtitle ? 1 : 0,
                "localSubtitledWorks": [],
                "withPlaylistStatus": [],
            ]
        )
    }

    func recommend(page: Int, subtitle: Bool, recommenderUuid: String) async throws -> RawWorkList {
        try await request(
            RawWorkList.self, "POST", "recommender/recommend-for-user",
            body: [
                "keyword": " ",
                "recommenderUuid": recommenderUuid,
                "page": page,
                "subtitle": subtitle ? 1 : 0,
                "localSubtitledWorks": [],
                "withPlaylistStatus": [],
            ]
        )
    }

    func similarWorks(itemId: Int) async throws -> RawWorkList {
        try await request(
            RawWorkList.self, "POST", "recommender/item-neighbors",
            body: [
                "keyword": "",
                "itemId": itemId,
                "localSubtitledWorks": [],
                "withPlaylistStatus": [],
            ]
        )
    }

    func search(_ params: SearchParams, page: Int, pageSize: Int) async throws -> RawWorkList {
        var filters: [String] = []
        func clean(_ value: String) -> String {
            value.replacingOccurrences(of: "$", with: "").trimmingCharacters(in: .whitespaces)
        }
        for tag in params.tags {
            let value = clean(tag)
            if !value.isEmpty { filters.append("$tag:\(value)$") }
        }
        for tag in params.greyTags {
            let value = clean(tag)
            if !value.isEmpty { filters.append("$tagw:\(value)$") }
        }
        if !clean(params.circle).isEmpty { filters.append("$circle:\(clean(params.circle))$") }
        if !clean(params.va).isEmpty { filters.append("$va:\(clean(params.va))$") }
        if !params.age.isEmpty { filters.append("$age:\(params.age)$") }
        let keyword = params.keyword.trimmingCharacters(in: .whitespaces)
        if !keyword.isEmpty { filters.append(keyword) }

        let query = listParams(
            page: page, pageSize: pageSize,
            order: params.order, asc: params.asc, subtitle: params.subtitle
        )
        let content = filters.joined(separator: " ")
        if content.isEmpty {
            return try await request(RawWorkList.self, "GET", "works", query: query)
        }
        let encoded = Self.encodeURIComponent(content)
            .replacingOccurrences(of: "%2F", with: "%252F", options: .caseInsensitive)
        return try await request(RawWorkList.self, "GET", "search/\(encoded)", query: query)
    }

    /// Equivalent of JavaScript's `encodeURIComponent`.
    static func encodeURIComponent(_ value: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-_.!~*'()")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }

    func getWork(workId: Int) async throws -> RawWork {
        try await request(RawWork.self, "GET", "work/\(workId)")
    }

    func getTracks(workId: Int) async throws -> [RawTrack] {
        let data = try await requestData("GET", "tracks/\(workId)", query: ["v": "2"])
        do {
            return try JSONDecoder().decode([RawTrack].self, from: data)
        } catch {
            if let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let message = object["error"] as? String {
                throw HTTPError.server(message)
            }
            throw HTTPError.server("服务器没有返回可用的音轨")
        }
    }

    func getTags() async -> [TagInfo] {
        guard let raw = try? await request([RawTag].self, "GET", "tags/") else { return [] }
        return raw
            .map { TagInfo(id: $0.id, name: Self.localizedName($0), count: $0.count) }
            .filter { !$0.name.isEmpty }
            .sorted { ($0.count ?? 0) > ($1.count ?? 0) }
    }

    static func localizedName(_ tag: RawTag) -> String {
        if let name = tag.name, !name.isEmpty { return name }
        return tag.i18n?["zh-cn"]?.name ?? tag.i18n?["ja-jp"]?.name ?? ""
    }

    func getCircles() async -> [RawCircle] {
        ((try? await request([RawCircle].self, "GET", "circles")) ?? [])
    }

    func getVas() async -> [RawVa] {
        ((try? await request([RawVa].self, "GET", "vas")) ?? [])
    }

    func randomWorks(page: Int, pageSize: Int, subtitle: Bool) async throws -> RawWorkList {
        try await request(
            RawWorkList.self, "GET", "works",
            query: [
                "page": String(page),
                "pageSize": String(pageSize),
                "subtitle": subtitle ? "1" : "0",
                "order": "betterRandom",
            ]
        )
    }

    // MARK: - Reviews (favorites)

    func getReviews(page: Int = 1, pageSize: Int = 100, progress: String? = nil) async throws -> RawWorkList {
        var query: [String: String] = [
            "order": "id", "sort": "asc",
            "page": String(page), "pageSize": String(pageSize),
        ]
        if let progress { query["filter"] = progress }
        return try await request(RawWorkList.self, "GET", "review", query: query)
    }

    /// Loads every work ID in the account's favourites (paged `GET review`).
    func getAllReviewIds() async -> [Int] {
        let pageSize = 100
        var ids = Set<Int>()
        func collect(_ result: RawWorkList?) {
            for work in result?.works ?? [] where work.id > 0 { ids.insert(work.id) }
        }
        guard let first = try? await getReviews(page: 1, pageSize: pageSize) else { return [] }
        collect(first)
        let total = first.pagination?.totalCount ?? 0
        if total <= 0 {
            for page in 2...50 {
                guard let result = try? await getReviews(page: page, pageSize: pageSize) else { break }
                if result.works?.isEmpty != false { break }
                collect(result)
                if page * pageSize >= (result.pagination?.totalCount ?? 0) { break }
            }
            return Array(ids)
        }
        let pages = min(50, Int(ceil(Double(total) / Double(pageSize))))
        guard pages > 1 else { return Array(ids) }
        let workers = min(4, pages - 1)
        await withTaskGroup(of: [Int].self) { group in
            for worker in 0..<workers {
                group.addTask {
                    var found: [Int] = []
                    var page = 2 + worker
                    while page <= pages {
                        if let result = try? await self.getReviews(page: page, pageSize: pageSize) {
                            found += (result.works ?? []).map(\.id).filter { $0 > 0 }
                        }
                        page += workers
                    }
                    return found
                }
            }
            for await found in group { ids.formUnion(found) }
        }
        return Array(ids)
    }

    func saveReview(
        workId: Int,
        rating: Int?? = nil,
        reviewText: String? = nil,
        progress: ReviewProgress?? = nil
    ) async throws {
        var body: [String: Any] = ["work_id": workId]
        if let rating { body["rating"] = rating as Any }
        if let reviewText { body["review_text"] = reviewText }
        if let progress { body["progress"] = progress?.rawValue as Any }
        let data = try await requestData(
            "PUT", "review", query: ["starOnly": "false"], body: body
        )
        let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        guard object?["message"] is String else {
            throw HTTPError.server("保存收藏失败：服务器没有确认结果。")
        }
    }

    func deleteReview(workId: Int) async throws {
        _ = try await requestData("DELETE", "review", query: ["work_id": String(workId)])
    }

    // MARK: - Playlists

    func getPlaylists(page: Int = 1, pageSize: Int = 100, filterBy: String = "all") async throws -> RawPlaylistList {
        try await request(
            RawPlaylistList.self, "GET", "playlist/get-playlists",
            query: ["page": String(page), "pageSize": String(pageSize), "filterBy": filterBy]
        )
    }

    func getPlaylistWorks(playlistId: String, page: Int = 1, pageSize: Int = 30) async throws -> RawWorkList {
        try await request(
            RawWorkList.self, "GET", "playlist/get-playlist-works",
            query: ["id": playlistId, "page": String(page), "pageSize": String(pageSize)]
        )
    }

    func createPlaylist(name: String, description: String = "", privacy: Int = 0) async throws -> String {
        struct Result: Decodable { var id: String }
        let result = try await request(
            Result.self, "POST", "playlist/create-playlist",
            body: [
                "name": name, "description": description, "privacy": privacy,
                "locale": "zh-CN", "works": [],
            ]
        )
        return result.id
    }

    func editPlaylist(playlistId: String, name: String, description: String, privacy: Int) async throws {
        _ = try await requestData(
            "POST", "playlist/edit-playlist-metadata",
            body: ["id": playlistId, "data": ["name": name, "description": description, "privacy": privacy]]
        )
    }

    func addWorksToPlaylist(playlistId: String, workIds: [Int]) async throws {
        _ = try await requestData(
            "POST", "playlist/add-works-to-playlist",
            body: ["id": playlistId, "works": workIds]
        )
    }

    func removeWorksFromPlaylist(playlistId: String, workIds: [Int]) async throws {
        _ = try await requestData(
            "POST", "playlist/remove-works-from-playlist",
            body: ["id": playlistId, "works": workIds]
        )
    }

    func deletePlaylist(playlistId: String) async throws {
        _ = try await requestData("POST", "playlist/delete-playlist", body: ["id": playlistId])
    }

    // MARK: - Diagnostics

    func ping() async throws -> Double {
        let started = Date()
        _ = try await requestData("GET", "works", query: ["page": "1", "pageSize": "1"], auth: false)
        return Date().timeIntervalSince(started) * 1000
    }

    func testConnection() async throws -> (ok: Bool, latency: Double, user: String?) {
        let started = Date()
        let user = try await me()
        return (user?.loggedIn == true, Date().timeIntervalSince(started) * 1000, user?.name)
    }
}
