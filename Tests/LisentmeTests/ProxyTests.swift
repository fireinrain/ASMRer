import XCTest
@testable import Lisentme

final class ProxyTests: XCTestCase {
    @MainActor
    func testProxyNormalization() {
        XCTAssertEqual(ProxyNormalizer.normalize(" 127.0.0.1:7890 "), "http://127.0.0.1:7890")
        XCTAssertEqual(ProxyNormalizer.normalize("http://a:1"), "http://a:1")
        XCTAssertEqual(ProxyNormalizer.normalize("socks5://a:2"), "socks5h://a:2")
        XCTAssertEqual(ProxyNormalizer.normalize("socks4://a:3"), "socks4a://a:3")
        XCTAssertEqual(ProxyNormalizer.normalize(""), "")
    }

    @MainActor
    func testProxyResolutionAndMirrorProbing() async throws {
        let resolver = ProxyResolver()
        resolver.apiBaseUrl = TestSupport.apiBase
        resolver.requestTimeout = 20

        let resolution = await resolver.refresh(forceDetection: true, probeAll: true)
        XCTAssertFalse(resolution.candidates.isEmpty)
        XCTAssertTrue(
            resolution.candidates.contains { $0.ok },
            "at least one candidate must reach the API: \(resolution.error ?? "")"
        )
        if resolution.source != .direct {
            XCTAssertNotNil(resolver.effectiveProxy)
        }

        let probes = await resolver.probeApiMirrors(timeout: 8)
        XCTAssertEqual(probes.count, ApiMirror.builtIn.count)
        XCTAssertTrue(probes.contains { $0.ok }, "at least one API mirror should respond")
    }
}
