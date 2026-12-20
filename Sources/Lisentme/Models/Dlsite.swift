import Foundation

struct DlsiteReview: Identifiable, Hashable {
    var id: String
    var author: String
    var title: String
    var text: String
    var rating: Int?
    var date: String
    var spoiler: Bool
    var recommend: Bool
    var translatedText: String?
}

struct DlsiteReviewPage {
    var sourceId: String
    var productName: String
    var reviews: [DlsiteReview]
    var page: Int
    var pageSize: Int
    var total: Int
    var hasMore: Bool
}
