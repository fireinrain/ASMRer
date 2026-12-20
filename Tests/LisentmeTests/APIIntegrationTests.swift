import XCTest
@testable import Lisentme

/// Exercises every asmr.one API method against the live service,
/// mirroring the endpoint inventory of the original `src/api.ts`.
final class APIIntegrationTests: XCTestCase {
    // MARK: Auth

    func testAuthEndpoints() async throws {
        let api = TestSupport.makeClient()
        _ = try await api.registrationStatus()

        let login = try await api.login(name: "guest", password: "guest")
        XCTAssertFalse(login.token.isEmpty)
        XCTAssertFalse(login.user.name.isEmpty)
        api.token = login.token

        let me = try await api.me()
        XCTAssertEqual(me?.name, login.user.name)

        let latency = try await api.ping()
        XCTAssertGreaterThanOrEqual(latency, 0)

        let connection = try await api.testConnection()
        XCTAssertTrue(connection.ok, "testConnection should report a logged-in user")
    }

    func testRegisterRejectsInvalidInput() async throws {
        let api = TestSupport.makeClient()
        do {
            _ = try await api.register(name: "", password: "", recommenderUuid: nil)
            XCTFail("registering with empty credentials should fail")
        } catch {
            // Expected: the server rejects it and no account is created.
        }
    }

    // MARK: Works

    func testWorksListAndDetail() async throws {
        let api = TestSupport.makeClient()
        let list = try await api.listWorks(
            page: 1, pageSize: 5, order: .release, asc: false, subtitle: false
        )
        let works = try XCTUnwrap(list.works)
        XCTAssertFalse(works.isEmpty)
        XCTAssertGreaterThan(list.pagination?.totalCount ?? 0, 0)

        let first = try XCTUnwrap(works.first)
        let detail = try await api.getWork(workId: first.id)
        XCTAssertEqual(detail.id, first.id)

        let tracks = try await api.getTracks(workId: first.id)
        XCTAssertFalse(tracks.isEmpty)
    }

    func testSearchWithKeywordAndTag() async throws {
        let api = TestSupport.makeClient()
        var keyword = SearchParams()
        keyword.keyword = "耳"
        let byKeyword = try await api.search(keyword, page: 1, pageSize: 5)
        XCTAssertNotNil(byKeyword.works)

        let tags = await api.getTags()
        XCTAssertFalse(tags.isEmpty, "tag catalog should not be empty")
        guard let tag = tags.first else { return }
        var byTag = SearchParams()
        byTag.tags = [tag.name]
        let tagged = try await api.search(byTag, page: 1, pageSize: 5)
        XCTAssertNotNil(tagged.works)

        // Empty filters fall back to the plain works listing.
        let plain = try await api.search(SearchParams(), page: 1, pageSize: 2)
        XCTAssertFalse((plain.works ?? []).isEmpty)
    }

    func testCatalogEndpoints() async throws {
        let api = TestSupport.makeClient()
        _ = try await TestSupport.guestToken(api)
        let tags = await api.getTags()
        XCTAssertFalse(tags.isEmpty)
        let circles = await api.getCircles()
        XCTAssertFalse(circles.isEmpty)
        let vas = await api.getVas()
        XCTAssertFalse(vas.isEmpty)
    }

    func testRecommenderEndpoints() async throws {
        let api = TestSupport.makeClient()
        let popular = try await api.popular(page: 1, subtitle: false)
        XCTAssertFalse((popular.works ?? []).isEmpty)

        let login = try await api.login(name: "guest", password: "guest")
        api.token = login.token
        if let uuid = login.user.recommenderUuid, !uuid.isEmpty {
            let recommended = try await api.recommend(
                page: 1, subtitle: false, recommenderUuid: uuid
            )
            XCTAssertNotNil(recommended.works)
        }

        // Similar works may legitimately be empty for guests.
        _ = try await api.similarWorks(itemId: TestSupport.workId)

        let random = try await api.randomWorks(page: 1, pageSize: 5, subtitle: false)
        XCTAssertFalse((random.works ?? []).isEmpty)
    }

    // MARK: Reviews

    func testReviewReadEndpoints() async throws {
        let api = TestSupport.makeClient()
        _ = try await TestSupport.guestToken(api)

        let reviews = try await api.getReviews(page: 1, pageSize: 10)
        XCTAssertNotNil(reviews.works)

        let ids = await api.getAllReviewIds()
        XCTAssertEqual(Set(ids).count, ids.count, "favourite ids should be unique")
    }

    /// Adds a favourite without rating, then removes it again. Skipped when
    /// the work is already favourited so no existing data is touched.
    func testReviewWriteLifecycle() async throws {
        let api = TestSupport.makeClient()
        _ = try await TestSupport.guestToken(api)
        let existing = await api.getAllReviewIds()
        try XCTSkipIf(existing.contains(TestSupport.workId), "work already favourited")

        try await api.saveReview(workId: TestSupport.workId)
        do {
            _ = try await api.getReviews(page: 1, pageSize: 5)
            try await api.deleteReview(workId: TestSupport.workId)
        } catch {
            try? await api.deleteReview(workId: TestSupport.workId)
            throw error
        }
    }

    // MARK: Playlists

    func testPlaylistEndpoints() async throws {
        let api = TestSupport.makeClient()
        _ = try await TestSupport.guestToken(api)

        let list = try await api.getPlaylists()
        XCTAssertNotNil(list.playlists)
        if let first = list.playlists?.first {
            let works = try await api.getPlaylistWorks(playlistId: first.id)
            XCTAssertNotNil(works.works)
        }

        // The guest account is not allowed to create playlists. This documents
        // the server-side guard that the UI must respect.
        do {
            let id = try await api.createPlaylist(name: "lisentme-test")
            try? await api.deletePlaylist(playlistId: id)
            XCTFail("guest account should not be allowed to create playlists")
        } catch {
            XCTAssertTrue("\(error)".contains("guest"), "unexpected error: \(error)")
        }
    }

    // MARK: DLsite

    func testDlsiteReviewEndpoint() async throws {
        let http = HTTPClient()
        http.configure(proxy: TestSupport.proxy, timeout: 30)
        let service = DlsiteService(http: http)
        let page = try await service.fetch(sourceId: "RJ01430646", page: 1, pageSize: 5)
        XCTAssertEqual(page.sourceId, "RJ01430646")
        XCTAssertEqual(page.page, 1)
        XCTAssertEqual(page.pageSize, 5)

        // Translation is best-effort: on network failure the original text
        // is returned instead of an empty string.
        let translated = await service.translate(["こんにちは"], target: "zh-CN")
        XCTAssertEqual(translated.count, 1)
        XCTAssertFalse(translated[0].isEmpty)
    }

    // MARK: Local conversion / download planning

    @MainActor
    func testConvertAndDownloadPlanning() async throws {
        let api = TestSupport.makeClient()
        let raw = try await api.getWork(workId: TestSupport.workId)
        let rawTracks = try await api.getTracks(workId: TestSupport.workId)

        let server = MediaServer()
        let summary = Convert.toWorkSummary(raw, media: server)
        let detail = Convert.toWorkDetail(raw, media: server)
        XCTAssertEqual(summary.id, TestSupport.workId)
        XCTAssertEqual(detail.id, TestSupport.workId)

        let tracks = Convert.buildWorkTracks(
            work: summary, rawTracks: rawTracks, media: server,
            preferred: .mp3, preferSoundEffect: false
        )
        XCTAssertFalse(tracks.groups.isEmpty)

        let files = DownloadManager.buildFiles(
            work: summary, tracks: tracks, preference: .default
        )
        XCTAssertFalse(files.isEmpty)
        XCTAssertTrue(files.allSatisfy { !$0.relativePath.isEmpty && !$0.url.isEmpty })
        XCTAssertEqual(
            Set(files.map(\.relativePath)).count, files.count,
            "download destinations must be unique"
        )
        XCTAssertEqual(DownloadManager.safeName("a/b:c*d?"), "a_b_c_d_")
    }
}
