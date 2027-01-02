import XCTest
@testable import Posterior

final class ReaderNoteContractTests: XCTestCase {
    private func readerScript() throws -> String {
        if let url = Bundle.main.url(forResource: "reader", withExtension: "js", subdirectory: "Reader") {
            return try String(contentsOf: url, encoding: .utf8)
        }
        // Source-tree fallback keeps the contract check useful when the test
        // bundle is built without the app's folder reference.
        let source = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("App")
            .appendingPathComponent("Resources")
            .appendingPathComponent("Reader")
            .appendingPathComponent("reader.js")
        return try String(contentsOf: source, encoding: .utf8)
    }

    func testReaderScriptOwnsTheCaptureAndMarkBridge() throws {
        let script = try readerScript()
        XCTAssertTrue(script.contains("window.posteriorCaptureReadingAnchor = function"))
        XCTAssertTrue(script.contains("window.posteriorApplyNotes = function"))
        XCTAssertTrue(script.contains("window.posteriorRefreshNoteMarks = function"))
        XCTAssertTrue(script.contains("window.posteriorFocusLines = function"))
        XCTAssertTrue(script.contains("window.posteriorChapters = function"))
        XCTAssertTrue(script.contains("window.posteriorScrollToChapter = function"))
        XCTAssertTrue(script.contains("messageHandlers.posteriorNotes.postMessage"))
        XCTAssertTrue(script.contains("data-posterior-note-layer"))
        XCTAssertFalse(script.contains("posterior://"))
    }

    func testReaderTemplateKeepsTheArticleRootAndLoadsTheBridgeFile() {
        let document = ReaderDocument(
            id: "post-1",
            forum: .lessWrong,
            title: "A post",
            context: nil,
            author: "Author",
            authorURL: nil,
            postedAt: nil,
            readTimeMinutes: 5,
            scoreText: "1",
            sourceURL: "https://www.lesswrong.com/posts/post-1",
            bodyHTML: "<p>Body.</p>",
            plainText: "Body.",
            kind: .post,
            archiveID: nil
        )
        let html = ReaderTemplate.document(for: document, includeVoting: true)
        XCTAssertTrue(html.contains("class=\"post-body\""))
        XCTAssertTrue(html.contains("Assets/reader.js"))
        XCTAssertTrue(html.contains("id=\"post-voting\""))
        XCTAssertTrue(html.contains("class=\"post-footer\""))
    }
}
