import XCTest
@testable import Posterior

final class AppUserAgentTests: XCTestCase {
    func testUserAgentStaysBrowserCompatible() {
        // The EA Forum's Vercel protection rejects a bare Posterior token with
        // HTTP 429 "requires a challenge"; a browser prefix is required.
        XCTAssertTrue(AppUserAgent.value.hasPrefix("Mozilla/5.0 "))
        XCTAssertTrue(AppUserAgent.value.contains("Posterior/1.0"))
    }
}
