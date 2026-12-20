import XCTest
@testable import Lisentme

/// Exercises every loopback media-server route: health, token guard,
/// URL validation, image/stream proxying, Range/HEAD handling, disk cache
/// and the `/local` + `/background` file endpoints.
final class MediaServerTests: XCTestCase {
    private var server: MediaServer!
    private var root: String!
    private var backgrounds: String!

    override func setUp() async throws {
        root = try TestSupport.temporaryDirectory("root")
        backgrounds = try TestSupport.temporaryDirectory("bg")
        let downloadRoot = root!
        server = MediaServer()
        server.configure(proxy: TestSupport.proxy, timeout: 30, cacheLimit: 256 * 1024 * 1024)
        server.downloadDirProvider = { downloadRoot }
        server.builtinBackgroundsDir = URL(fileURLWithPath: backgrounds)
        try await server.start()
        XCTAssertFalse(server.baseUrl.isEmpty)
    }

    override func tearDown() async throws {
        server?.stop()
        if let root { try? FileManager.default.removeItem(atPath: root) }
        if let backgrounds { try? FileManager.default.removeItem(atPath: backgrounds) }
    }

    // MARK: Routing and validation

    func testHealthHasNoTokenRequirement() async throws {
        let health = try await TestSupport.fetch(server.baseUrl + "/health")
        XCTAssertEqual(health.status, 200)
        XCTAssertTrue(health.text.contains("\"ok\":true"))
    }

    func testTokenGuard() async throws {
        let response = try await TestSupport.fetch(
            server.baseUrl + "/stream?u=https%3A%2F%2Fraw.kiko-play-niptan.one%2Fx"
        )
        XCTAssertEqual(response.status, 403)
    }

    func testRequestValidation() async throws {
        let token = server.token
        let missing = try await TestSupport.fetch("\(server.baseUrl)/stream?token=\(token)")
        XCTAssertEqual(missing.status, 400)

        let unsafe = try await TestSupport.fetch(
            "\(server.baseUrl)/stream?token=\(token)&u=\(MediaServer.escape("http://127.0.0.1:9/x.mp3"))"
        )
        XCTAssertEqual(unsafe.status, 400)

        let untrusted = try await TestSupport.fetch(
            "\(server.baseUrl)/image?token=\(token)&u=\(MediaServer.escape("https://example.com/a.jpg"))"
        )
        XCTAssertEqual(untrusted.status, 400)

        let unknown = try await TestSupport.fetch("\(server.baseUrl)/nope?token=\(token)")
        XCTAssertEqual(unknown.status, 404)

        let options = try await TestSupport.fetch("\(server.baseUrl)/stream", method: "OPTIONS")
        XCTAssertEqual(options.status, 204)
    }

    // MARK: Remote proxying

    func testImageProxyAndMemoryCache() async throws {
        let remote = "https://api.asmr.one/api/cover/\(TestSupport.workId).jpg?type=240x240"
        let url = server.imageUrl(remote)
        let first = try await TestSupport.fetch(url)
        XCTAssertEqual(first.status, 200, first.text)
        XCTAssertTrue((first.header("content-type") ?? "").hasPrefix("image/"))
        XCTAssertFalse(first.body.isEmpty)

        let second = try await TestSupport.fetch(url)
        XCTAssertEqual(second.status, 200)
        XCTAssertEqual(second.body, first.body)
    }

    func testStreamTextFullFetch() async throws {
        let api = TestSupport.makeClient()
        let tracks = try await api.getTracks(workId: TestSupport.workId)
        let text = try XCTUnwrap(
            TestSupport.flatten(tracks).first {
                $0.type == "text" && !($0.mediaStreamUrl ?? $0.mediaDownloadUrl ?? "").isEmpty
            }
        )
        let remote = try XCTUnwrap(text.mediaStreamUrl ?? text.mediaDownloadUrl)
        let full = try await TestSupport.fetch(server.streamUrl(remote))
        XCTAssertEqual(full.status, 200, full.text)
        XCTAssertFalse(full.body.isEmpty)
    }

    func testStreamRangeHeadAnd416() async throws {
        let remote = try await smallestAudioURL()
        let url = server.streamUrl(remote)

        let ranged = try await TestSupport.fetch(url, headers: ["Range": "bytes=0-99"])
        XCTAssertEqual(ranged.status, 206)
        XCTAssertEqual(ranged.body.count, 100)
        XCTAssertTrue((ranged.header("content-range") ?? "").hasPrefix("bytes 0-99/"))

        let head = try await TestSupport.fetch(url, method: "HEAD")
        XCTAssertEqual(head.status, 200)
        XCTAssertTrue(head.body.isEmpty)
        XCTAssertNotNil(head.header("content-length"))

        let invalid = try await TestSupport.fetch(url, headers: ["Range": "bytes=999999999-"])
        XCTAssertEqual(invalid.status, 416)
    }

    private func smallestAudioURL() async throws -> String {
        let api = TestSupport.makeClient()
        let tracks = try await api.getTracks(workId: TestSupport.workId)
        let smallest = TestSupport.flatten(tracks)
            .filter { $0.type == "audio" }
            .compactMap { node -> (url: String, size: Int)? in
                guard let url = node.mediaStreamUrl ?? node.mediaDownloadUrl else { return nil }
                return (url, node.size ?? Int.max)
            }
            .min { $0.size < $1.size }
        return try XCTUnwrap(smallest?.url)
    }

    func testAudioStreamIsCachedOnDisk() async throws {
        let remote = try await smallestAudioURL()

        let response = try await TestSupport.fetch(server.streamUrl(remote))
        XCTAssertEqual(response.status, 200, response.text)
        XCTAssertFalse(response.body.isEmpty)

        var cached = server.cache.lookup(remote)
        for _ in 0..<25 where cached == nil {
            try await Task.sleep(nanoseconds: 200_000_000)
            cached = server.cache.lookup(remote)
        }
        XCTAssertNotNil(cached, "a fully streamed audio file should be cached on disk")
    }

    // MARK: Local files

    func testLocalFileServingAndPathSafety() async throws {
        let file = root + "/sample.mp3"
        try Data(repeating: 7, count: 1000).write(to: URL(fileURLWithPath: file))

        let full = try await TestSupport.fetch(server.localUrl(file))
        XCTAssertEqual(full.status, 200)
        XCTAssertEqual(full.body.count, 1000)

        let ranged = try await TestSupport.fetch(
            server.localUrl(file), headers: ["Range": "bytes=10-19"]
        )
        XCTAssertEqual(ranged.status, 206)
        XCTAssertEqual(ranged.body.count, 10)

        let outside = try await TestSupport.fetch(server.localUrl("/etc/hosts"))
        XCTAssertEqual(outside.status, 403)

        let sibling = try await TestSupport.fetch(server.localUrl(root + "-evil/a.mp3"))
        XCTAssertEqual(sibling.status, 403)

        let missing = try await TestSupport.fetch(server.localUrl(root + "/missing.mp3"))
        XCTAssertEqual(missing.status, 404)

        let unsupported = root + "/notes.xyz"
        try Data("x".utf8).write(to: URL(fileURLWithPath: unsupported))
        let rejected = try await TestSupport.fetch(server.localUrl(unsupported))
        XCTAssertEqual(rejected.status, 403)
    }

    func testBackgroundServing() async throws {
        let none = try await TestSupport.fetch(server.backgroundUrl(name: nil))
        XCTAssertEqual(none.status, 404)

        let image = backgrounds + "/bg.png"
        try Data([0x89, 0x50, 0x4E, 0x47]).write(to: URL(fileURLWithPath: image))
        let ok = try await TestSupport.fetch(server.backgroundUrl(name: "bg.png"))
        XCTAssertEqual(ok.status, 200)
        XCTAssertEqual(ok.header("content-type"), "image/png")

        let traversal = try await TestSupport.fetch(server.backgroundUrl(name: "../bg.png"))
        XCTAssertEqual(traversal.status, 403)

        // The configured background image is served without a `name`.
        let configured = root + "/wall.png"
        try Data([0x89, 0x50]).write(to: URL(fileURLWithPath: configured))
        server.backgroundImageProvider = { configured }
        let direct = try await TestSupport.fetch(server.backgroundUrl(name: nil))
        XCTAssertEqual(direct.status, 200)
    }
}
