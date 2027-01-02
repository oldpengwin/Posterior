import Foundation
import XCTest
@testable import Posterior

final class AppUserAgentTests: XCTestCase {
    func testUserAgentStaysBrowserCompatible() {
        // The EA Forum's Vercel protection rejects a bare Posterior token with
        // HTTP 429 "requires a challenge"; a browser prefix is required.
        XCTAssertTrue(AppUserAgent.value.hasPrefix("Mozilla/5.0 "))
        XCTAssertTrue(AppUserAgent.value.contains("Posterior/1.0"))
        XCTAssertTrue(AppUserAgent.browserFallback.hasPrefix("Mozilla/5.0 (iPhone"))
    }

    func testEAChallengeRetriesOnceWithTheBrowserFallback() async throws {
        ChallengeStubProtocol.requests = []
        ChallengeStubProtocol.handler = { request in
            if request.value(forHTTPHeaderField: "User-Agent") == AppUserAgent.browserFallback {
                return (200, Data(#"{"data":{"posts":{"results":[]}}}"#.utf8))
            }
            return (429, Data(#"{"error":{"code":"challenge"}}"#.utf8))
        }

        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [ChallengeStubProtocol.self]
        let api = ForumAPI(
            forum: .eaForum,
            session: URLSession(configuration: configuration),
            baseURL: URL(string: "https://forum.example.test")
        )

        let posts = try await api.posts(view: "frontpage", limit: 1)
        XCTAssertTrue(posts.isEmpty)
        XCTAssertEqual(ChallengeStubProtocol.requests.count, 2)
        XCTAssertEqual(
            ChallengeStubProtocol.requests.first?.value(forHTTPHeaderField: "User-Agent"),
            AppUserAgent.value
        )
        XCTAssertEqual(
            ChallengeStubProtocol.requests.last?.value(forHTTPHeaderField: "User-Agent"),
            AppUserAgent.browserFallback
        )
    }
}

private final class ChallengeStubProtocol: URLProtocol {
    nonisolated(unsafe) static var requests: [URLRequest] = []
    nonisolated(unsafe) static var handler: ((URLRequest) -> (Int, Data))?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.requests.append(request)
        let (status, data) = Self.handler?(request) ?? (500, Data())
        let response = HTTPURLResponse(
            url: request.url!,
            statusCode: status,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "application/json"]
        )!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
