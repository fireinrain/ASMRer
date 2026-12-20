import Foundation

/// Fetches DLsite reviews and offers best-effort translation.
final class DlsiteService {
    var http: HTTPClient

    init(http: HTTPClient) {
        self.http = http
    }

    static func normalizeSourceId(_ value: String) -> String? {
        let id = value.trimmingCharacters(in: .whitespaces).uppercased()
        guard id.range(of: "^[A-Z]{2}\\d{4,}$", options: .regularExpression) != nil else {
            return nil
        }
        return id
    }

    func fetch(sourceId: String, page: Int, pageSize: Int) async throws -> DlsiteReviewPage {
        guard let id = Self.normalizeSourceId(sourceId) else {
            throw HTTPError.server("无效的作品编号。")
        }
        var components = URLComponents(string: "https://www.dlsite.com/maniax/api/review")!
        components.queryItems = [
            URLQueryItem(name: "product_id", value: id),
            URLQueryItem(name: "limit", value: String(pageSize)),
            URLQueryItem(name: "mix_pickup", value: "false"),
            URLQueryItem(name: "page", value: String(max(1, page))),
            URLQueryItem(name: "order", value: "regist_d"),
            URLQueryItem(name: "locale", value: "zh_CN"),
        ]
        guard let url = components.url else { throw HTTPError.invalidResponse }
        let (data, _) = try await http.data(
            method: "GET", url: url,
            headers: ["User-Agent": "Mozilla/5.0", "Accept": "application/json"]
        )
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw HTTPError.server("评论响应格式不正确。")
        }
        if object["is_success"] as? Bool == false {
            throw HTTPError.server(object["error_msg"] as? String ?? "获取评论失败。")
        }
        let list = object["review_list"] as? [[String: Any]] ?? []
        var reviews: [DlsiteReview] = []
        for (index, item) in list.enumerated() {
            func text(_ key: String) -> String {
                (item[key] as? String) ?? ""
            }
            let rate = Double(text("rate")) ?? 0
            reviews.append(DlsiteReview(
                id: text("member_review_id").isEmpty ? "review-\(index)" : text("member_review_id"),
                author: text("nick_name").isEmpty ? "匿名" : text("nick_name"),
                title: text("review_title"),
                text: text("review_text"),
                rating: rate > 0 ? min(5, max(1, Int(rate.rounded()))) : nil,
                date: text("regist_date").isEmpty ? text("entry_date") : text("regist_date"),
                spoiler: text("spoiler") == "1",
                recommend: text("recommend") == "1",
                translatedText: nil
            ))
        }
        let total = max((page - 1) * pageSize + reviews.count, 0)
        return DlsiteReviewPage(
            sourceId: id, productName: object["product_name"] as? String ?? "",
            reviews: reviews, page: page, pageSize: pageSize, total: total,
            hasMore: reviews.count >= pageSize
        )
    }

    /// Translates texts through the public Google Translate endpoint,
    /// reusing a persistent cache so repeated lines cost no request.
    func translate(_ texts: [String], target: String) async -> [String] {
        var results = Array(repeating: "", count: texts.count)
        var pending: [(index: Int, text: String, key: String)] = []
        for (index, text) in texts.enumerated() {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else {
                results[index] = text
                continue
            }
            let key = "\(target):\(trimmed)"
            if let cached = Self.cachedTranslation(key) {
                results[index] = cached
            } else {
                pending.append((index, trimmed, key))
            }
        }
        for item in pending {
            guard let translated = await requestTranslation(item.text, target: target),
                  !translated.isEmpty
            else {
                results[item.index] = texts[item.index]
                continue
            }
            results[item.index] = translated
            Self.storeTranslation(translated, for: item.key)
        }
        return results
    }

    private func requestTranslation(_ trimmed: String, target: String) async -> String? {
        var components = URLComponents(string: "https://translate.googleapis.com/translate_a/single")!
        components.queryItems = [
            URLQueryItem(name: "client", value: "gtx"),
            URLQueryItem(name: "sl", value: "auto"),
            URLQueryItem(name: "tl", value: target),
            URLQueryItem(name: "dt", value: "t"),
            URLQueryItem(name: "q", value: trimmed),
        ]
        guard let url = components.url,
              let (data, _) = try? await http.data(method: "GET", url: url),
              let array = try? JSONSerialization.jsonObject(with: data) as? [Any],
              let sentences = array.first as? [Any]
        else { return nil }
        return sentences.compactMap { sentence -> String? in
            guard let pair = sentence as? [Any], let value = pair.first as? String else { return nil }
            return value
        }.joined()
    }

    // MARK: Translation cache

    private static let cacheLock = NSLock()
    private static var cache: [String: String] = loadCache()
    private static let cacheLimit = 2000
    private static var cacheURL: URL {
        AppPaths.support.appendingPathComponent("translations.json")
    }

    private static func loadCache() -> [String: String] {
        guard let data = try? Data(contentsOf: cacheURL),
              let object = try? JSONDecoder().decode([String: String].self, from: data)
        else { return [:] }
        return object
    }

    static func cachedTranslation(_ key: String) -> String? {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        return cache[key]
    }

    static func storeTranslation(_ value: String, for key: String) {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        cache[key] = value
        if cache.count > cacheLimit {
            for key in cache.keys.prefix(cache.count - cacheLimit) { cache.removeValue(forKey: key) }
        }
        if let data = try? JSONEncoder().encode(cache) {
            try? FileManager.default.createDirectory(
                at: AppPaths.support, withIntermediateDirectories: true
            )
            try? data.write(to: cacheURL, options: .atomic)
        }
    }

    static func translationTarget(_ language: Language) -> String {
        switch language {
        case .zhCN: "zh-CN"
        case .zhTW: "zh-TW"
        case .en: "en"
        case .ja: "ja"
        }
    }
}
