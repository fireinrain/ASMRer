import Foundation

// Raw payloads returned by the asmr.one API. Field names follow the JSON.

struct RawCircle: Decodable, Sendable {
    var id: Int?
    var name: String?
    var sourceId: String?
    var count: Int?
    var i18n: [String: RawI18nName]?
}

/// Accepts a JSON string or number and normalizes it to a String.
struct FlexibleString: Decodable, Sendable {
    var value: String?

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let string = try? container.decode(String.self) {
            value = string
        } else if let number = try? container.decode(Int.self) {
            value = String(number)
        } else if let number = try? container.decode(Double.self) {
            value = String(number)
        } else {
            value = nil
        }
    }
}

struct RawVa: Decodable, Sendable {
    var id: FlexibleString?
    var name: String?
    var count: Int?
    var i18n: [String: RawI18nName]?
}

struct RawI18nName: Decodable, Sendable {
    var name: String?
}

struct RawTag: Decodable, Sendable {
    var id: Int
    var name: String?
    var count: Int?
    var i18n: [String: RawI18nName]?
}

struct RawWork: Decodable, Sendable {
    var id: Int
    var title: String?
    var name: String?
    var circle: RawCircle?
    var circleId: Int?
    var vas: [RawVa]?
    var tags: [RawTag]?
    var nsfw: Bool?
    var release: String?
    var createDate: String?
    var dlCount: Int?
    var price: Int?
    var reviewCount: Int?
    var rateCount: Int?
    var rateAverage: Double?
    var duration: Int?
    var hasSubtitle: Bool?
    var ageCategoryString: String?
    var sourceId: String?
    var sourceUrl: String?
    var progress: String?
    var userRating: Double?
    var reviewText: String?
    var samCoverUrl: String?
    var thumbnailCoverUrl: String?
    var mainCoverUrl: String?
    enum CodingKeys: String, CodingKey {
        case id, title, name, circle, vas, tags, nsfw, release, duration, price, progress
        case circleId = "circle_id"
        case createDate = "create_date"
        case dlCount = "dl_count"
        case reviewCount = "review_count"
        case rateCount = "rate_count"
        case rateAverage = "rate_average_2dp"
        case hasSubtitle = "has_subtitle"
        case ageCategoryString = "age_category_string"
        case sourceId = "source_id"
        case sourceUrl = "source_url"
        case userRating
        case reviewText = "review_text"
        case samCoverUrl, thumbnailCoverUrl, mainCoverUrl
    }
}

struct RawTrack: Decodable, Sendable {
    var type: String
    var title: String?
    var hash: String?
    var children: [RawTrack]?
    var work: RawTrackWork?
    var workTitle: String?
    var mediaStreamUrl: String?
    var mediaDownloadUrl: String?
    var streamLowQualityUrl: String?
    var duration: Double?
    var size: Int?
}

struct RawTrackWork: Decodable, Sendable {
    var id: Int?
    var sourceId: String?
    var sourceType: String?
}

struct RawPagination: Decodable, Sendable {
    var currentPage: Int?
    var pageSize: Int?
    var totalCount: Int?
}

struct RawWorkList: Decodable, Sendable {
    var works: [RawWork]?
    var pagination: RawPagination?
}

struct RawPlaylist: Decodable, Sendable {
    var id: String
    var name: String
    var privacy: Int?
    var description: String?
    var worksCount: Int?
    var latestWorkID: Int?
}

struct RawPlaylistList: Decodable, Sendable {
    var playlists: [RawPlaylist]?
    var pagination: RawPagination?
}

struct ApiUser: Decodable, Sendable {
    var loggedIn: Bool
    var name: String
    var group: String?
    var email: String?
    var recommenderUuid: String?
}

struct LoginResult: Decodable, Sendable {
    var user: ApiUser
    var token: String
}
