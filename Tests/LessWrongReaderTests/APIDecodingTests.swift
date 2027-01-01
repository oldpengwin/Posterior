import XCTest
@testable import LessWrongReader

final class APIDecodingTests: XCTestCase {
    private func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let string = try container.decode(String.self)
            guard let date = APIDate.parse(string) else {
                throw DecodingError.dataCorruptedError(in: container, debugDescription: "bad date")
            }
            return date
        }
        return decoder
    }

    func testPostDecodingKeepsTheFieldsTheFeedUses() throws {
        let json = """
        {
          "_id": "abc123",
          "title": "A post",
          "slug": "a-post",
          "pageUrl": "https://www.lesswrong.com/posts/abc123/a-post",
          "postedAt": "2027-01-01T17:10:56.812Z",
          "baseScore": 14,
          "commentCount": 3,
          "wordCount": 1200,
          "readTimeMinutes": 5,
          "draft": null,
          "user": {
            "_id": "u1",
            "displayName": "Zvi",
            "username": "Zvi",
            "slug": "zvi"
          },
          "tags": [{"name": "AI", "slug": "ai"}]
        }
        """
        let post = try decoder().decode(LWPost.self, from: Data(json.utf8))

        XCTAssertEqual(post.id, "abc123")
        XCTAssertEqual(post.title, "A post")
        XCTAssertEqual(post.authorLine, "Zvi")
        XCTAssertEqual(post.scoreText, "14")
        XCTAssertEqual(post.commentCount, 3)
        XCTAssertEqual(post.readTimeText, "5 min read")
        XCTAssertEqual(post.tagLine, "AI")
        XCTAssertEqual(post.postedAt, APIDate.parse("2027-01-01T17:10:56.812Z"))
        XCTAssertFalse(post.isEditableMarkdownDraft)
    }

    func testUserFallsBackToUsernameWhenDisplayNameIsMissing() {
        let user = LWUser(id: "u1", displayName: "  ", username: "benito")
        XCTAssertEqual(user.name, "benito")
        XCTAssertEqual(user.handle, "@benito")
        XCTAssertEqual(user.initials, "B")
    }

    func testDateParserHandlesFractionalSeconds() throws {
        let date = try XCTUnwrap(APIDate.parse("2026-12-16T03:25:11.782Z"))
        XCTAssertEqual(date.timeIntervalSince1970, 1_797_391_511.782, accuracy: 0.001)
    }

    func testAgeLabelsFollowLessWrongConventions() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertEqual(LWPost.ageText(for: now, now: now), "now")
        XCTAssertEqual(LWPost.ageText(for: now.addingTimeInterval(-3_600), now: now), "1h")
        XCTAssertEqual(LWPost.ageText(for: now.addingTimeInterval(-4 * 86_400), now: now), "4d")
    }
}
