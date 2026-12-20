import XCTest
@testable import Lisentme

/// Authenticated interface tests. Credentials come from the environment:
/// `LISENTME_TEST_USER` / `LISENTME_TEST_PASSWORD`. Every write is reverted
/// (created playlists are deleted, added favourites are removed again).
final class AccountIntegrationTests: XCTestCase {
    private var api: APIClient!

    private var credentials: (name: String, password: String)? {
        let env = ProcessInfo.processInfo.environment
        guard let name = env["LISENTME_TEST_USER"], !name.isEmpty,
              let password = env["LISENTME_TEST_PASSWORD"], !password.isEmpty
        else { return nil }
        return (name, password)
    }

    override func setUp() async throws {
        api = TestSupport.makeClient()
        guard let credentials else {
            throw XCTSkip("set LISENTME_TEST_USER / LISENTME_TEST_PASSWORD to run account tests")
        }
        let login = try await api.login(name: credentials.name, password: credentials.password)
        api.token = login.token
        XCTAssertEqual(login.user.name, credentials.name)
        XCTAssertTrue(login.user.loggedIn)
    }

    func testAccountProfile() async throws {
        let me = try await api.me()
        XCTAssertNotNil(me)
        XCTAssertTrue(me?.loggedIn ?? false)
        let connection = try await api.testConnection()
        XCTAssertTrue(connection.ok)
    }

    func testFavoritesRead() async throws {
        let reviews = try await api.getReviews(page: 1, pageSize: 10)
        XCTAssertNotNil(reviews.works)
        let ids = await api.getAllReviewIds()
        XCTAssertEqual(Set(ids).count, ids.count)
    }

    func testPlaylistLifecycle() async throws {
        let name = "lisentme-test-\(Int(Date().timeIntervalSince1970))"
        let id = try await api.createPlaylist(name: name, description: "temporary test list")
        do {
            try await api.addWorksToPlaylist(playlistId: id, workIds: [TestSupport.workId])
            let contents = try await api.getPlaylistWorks(playlistId: id)
            XCTAssertTrue((contents.works ?? []).contains { $0.id == TestSupport.workId })

            try await api.editPlaylist(
                playlistId: id, name: name + "-edited", description: "edited", privacy: 0
            )
            let list = try await api.getPlaylists()
            XCTAssertTrue(
                (list.playlists ?? []).contains { $0.id == id && $0.name == name + "-edited" },
                "edited playlist should be listed"
            )

            try await api.removeWorksFromPlaylist(playlistId: id, workIds: [TestSupport.workId])
            let after = try await api.getPlaylistWorks(playlistId: id)
            XCTAssertFalse((after.works ?? []).contains { $0.id == TestSupport.workId })

            try await api.deletePlaylist(playlistId: id)
        } catch {
            try? await api.deletePlaylist(playlistId: id)
            throw error
        }
    }

    func testFavoriteWriteUpdateDelete() async throws {
        let existing = Set(await api.getAllReviewIds())
        // Pick any work that is not favourited yet so nothing existing changes.
        let candidates = [TestSupport.workId, 1430646, 1683351, 1671143]
        guard let workId = candidates.first(where: { !existing.contains($0) }) else {
            throw XCTSkip("all candidate works are already favourited")
        }
        do {
            try await api.saveReview(workId: workId, rating: 5, reviewText: "lisentme test")
            var ids = Set(await api.getAllReviewIds())
            XCTAssertTrue(ids.contains(workId), "saved favourite should be indexed")

            // Updating an existing review must work too.
            try await api.saveReview(workId: workId, rating: 4, reviewText: "lisentme test updated")
            ids = Set(await api.getAllReviewIds())
            XCTAssertTrue(ids.contains(workId))

            try await api.deleteReview(workId: workId)
            ids = Set(await api.getAllReviewIds())
            XCTAssertFalse(ids.contains(workId), "deleted favourite should disappear")
        } catch {
            try? await api.deleteReview(workId: workId)
            throw error
        }
    }
}
