import XCTest
@testable import Lisentme

final class SmokeTests: XCTestCase {
    func testPureHelpers() {
        XCTAssertEqual(Size.parse("2 GB"), 2 * 1024 * 1024 * 1024)
        XCTAssertEqual(Format.duration(75), "1:15")
        XCTAssertEqual(ProxyNormalizer.normalize("127.0.0.1:7890"), "http://127.0.0.1:7890")
        XCTAssertEqual(ProxyNormalizer.normalize("socks5://127.0.0.1:1080"), "socks5h://127.0.0.1:1080")
        XCTAssertEqual(APIClient.encodeURIComponent("$tag:纯爱/甜蜜$"), "%24tag%3A%E7%BA%AF%E7%88%B1%2F%E7%94%9C%E8%9C%9C%24")
    }
}
