import XCTest
@testable import Posterior

final class EAForumRSSTests: XCTestCase {
    private let fixture = """
    <?xml version="1.0" encoding="UTF-8"?>
    <rss version="2.0" xmlns:dc="http://purl.org/dc/elements/1.1/">
      <channel>
        <title>EA Forum</title>
        <item>
          <title><![CDATA[A test EA post]]></title>
          <description><![CDATA[<p>Hello <strong>EA</strong> world.</p>]]></description>
          <link>https://forum.effectivealtruism.org/posts/post123/a-test-ea-post</link>
          <guid isPermaLink="false">fallback-guid</guid>
          <dc:creator><![CDATA[author_one]]></dc:creator>
          <pubDate>Sat, 02 Jan 2027 10:30:00 +0000</pubDate>
        </item>
      </channel>
    </rss>
    """

    func testRSSItemsBecomeReadablePosts() throws {
        let posts = try EAForumRSS.posts(from: Data(fixture.utf8))
        XCTAssertEqual(posts.count, 1)
        let post = try XCTUnwrap(posts.first)
        XCTAssertEqual(post.id, "post123")
        XCTAssertEqual(post.slug, "a-test-ea-post")
        XCTAssertEqual(post.title, "A test EA post")
        XCTAssertEqual(post.pageUrl, "https://forum.effectivealtruism.org/posts/post123/a-test-ea-post")
        XCTAssertEqual(post.user?.name, "author_one")
        XCTAssertEqual(post.contents?.html, "<p>Hello <strong>EA</strong> world.</p>")
        XCTAssertEqual(post.wordCount, 3)
        XCTAssertNotNil(post.postedAt)
        XCTAssertEqual(post.readTimeMinutesValue, 1)
    }

    func testMalformedRSSIsRejected() {
        XCTAssertThrowsError(try EAForumRSS.posts(from: Data("not xml".utf8)))
    }

    func testItemWithoutTitleOrLinkIsDropped() throws {
        let xml = fixture.replacingOccurrences(of: "A test EA post", with: "")
        let posts = try EAForumRSS.posts(from: Data(xml.utf8))
        XCTAssertTrue(posts.isEmpty)
    }
}
