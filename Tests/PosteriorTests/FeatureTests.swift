import XCTest
import PosteriorCore
@testable import Posterior

final class VotingTests: XCTestCase {
    func testClickingTheActiveDirectionRetractsTheVote() {
        let state = PostVoteState(score: 12, currentUserVote: "smallUpvote")
        XCTAssertEqual(state.direction, .up)
        XCTAssertEqual(PostVoteState.voteType(for: .up, currentVote: state.currentUserVote), "neutral")
        XCTAssertEqual(PostVoteState.voteType(for: .down, currentVote: state.currentUserVote), "smallDownvote")
        XCTAssertEqual(state.scoreText, "12")
    }

    func testBigVotesCountAsTheSameDirection() {
        let state = PostVoteState(score: 3.5, currentUserVote: "bigDownvote")
        XCTAssertEqual(state.direction, .down)
        XCTAssertEqual(PostVoteState.voteType(for: .down, currentVote: state.currentUserVote), "neutral")
        XCTAssertEqual(state.scoreText, "3.5")
    }
}

final class NarrationTimelineTests: XCTestCase {
    func testSentencesCoverTheAudioDuration() {
        let script = NarrationScript.segment("One two. Three four.\n\nFive six.")
        let timeline = NarrationTimeline.build(script: script, duration: 30)
        XCTAssertEqual(timeline.sentences.count, 3)
        XCTAssertEqual(timeline.sentences.first?.start ?? 99, 0, accuracy: 0.001)
        XCTAssertEqual(timeline.sentences.last?.end ?? 0, 30, accuracy: 0.001)
        for pair in zip(timeline.sentences, timeline.sentences.dropFirst()) {
            XCTAssertEqual(pair.0.end, pair.1.start, accuracy: 0.001)
        }
        XCTAssertEqual(timeline.sentence(at: 0)?.id, 0)
        XCTAssertEqual(timeline.sentence(at: 29.9)?.id, 2)
    }

    func testWordLookupStaysInsideTheSentence() {
        let script = NarrationScript.segment("The quick brown fox.")
        let timeline = NarrationTimeline.build(script: script, duration: 10)
        guard let sentence = timeline.sentences.first else {
            return XCTFail("expected a timed sentence")
        }
        let word = timeline.word(at: sentence.start + 0.01, in: sentence)
        XCTAssertEqual(word?.text, "The")
        XCTAssertNotNil(word?.range)
        XCTAssertFalse(sentence.words.isEmpty)
    }

    func testEmptyTimelineDoesNotInventSentences() {
        let timeline = NarrationTimeline.build(script: NarrationScript(paragraphs: []), duration: 10)
        XCTAssertTrue(timeline.isEmpty)
        XCTAssertNil(timeline.sentence(at: 1))
    }
}

final class NarrationRenderTimeoutTests: XCTestCase {
    func testStalledRenderTimesOutAndReturns() async {
        let text = String(repeating: "This is a sentence for the renderer. ", count: 400)
        do {
            _ = try await NarrationAudioRenderer.render(
                text: text,
                voiceIdentifier: nil,
                speed: 1,
                pitch: 1,
                timeout: .milliseconds(1)
            )
            XCTFail("expected the render timeout")
        } catch NarrationRenderError.timedOut {
            // expected
        } catch {
            XCTFail("expected timeout, got \(error)")
        }
    }
}

final class ReaderNavigationGateTests: XCTestCase {
    func testLateCallbackFromReplacedNavigationIsIgnored() {
        let first = NSObject()
        let second = NSObject()
        var gate = ReaderNavigationGate()
        gate.begin(first)
        XCTAssertTrue(gate.accepts(first))
        gate.begin(second)
        XCTAssertFalse(gate.finish(first))
        XCTAssertTrue(gate.accepts(second))
        XCTAssertTrue(gate.finish(second))
        XCTAssertFalse(gate.finish(second))
    }

    func testResetRejectsThePendingNavigation() {
        let navigation = NSObject()
        var gate = ReaderNavigationGate()
        gate.begin(navigation)
        gate.reset()
        XCTAssertFalse(gate.accepts(navigation))
    }
}

final class ReaderVoteFooterTests: XCTestCase {
    private func document(kind: OfflineContentKind = .post) -> ReaderDocument {
        ReaderDocument(
            id: "post-1",
            forum: .lessWrong,
            title: "A post",
            context: nil,
            author: "Author",
            authorURL: nil,
            postedAt: nil,
            readTimeMinutes: 5,
            scoreText: "1303",
            sourceURL: "https://www.lesswrong.com/posts/post-1",
            bodyHTML: "<p>Body.</p>",
            plainText: "Body.",
            kind: kind,
            archiveID: nil
        )
    }

    func testPostReaderPutsVotingAfterTheArticleAndBeforeTheOutboundFooter() {
        let html = ReaderTemplate.document(
            for: document(),
            vote: PostVoteState(score: 1303, currentUserVote: "smallUpvote"),
            includeVoting: true,
            voterSignedIn: true
        )
        XCTAssertTrue(html.contains("id=\"post-voting\""))
        XCTAssertTrue(html.contains("data-posterior-vote=\"up\""))
        XCTAssertTrue(html.contains(">1303</span> points"))
        XCTAssertTrue(html.contains("is-active"))
        XCTAssertTrue(html.contains("data-signed-in=\"true\""))

        guard let article = html.range(of: "post-body"),
              let voting = html.range(of: "id=\"post-voting\""),
              let footer = html.range(of: "class=\"post-footer\"") else {
            return XCTFail("expected article, voting and footer sections")
        }
        XCTAssertLessThan(article.lowerBound, voting.lowerBound)
        XCTAssertLessThan(voting.lowerBound, footer.lowerBound)
    }

    func testTheVoteFooterIsOnlyIncludedForPostReaderPages() {
        let withoutVoting = ReaderTemplate.document(for: document(), includeVoting: false)
        XCTAssertFalse(withoutVoting.contains("id=\"post-voting\""))
        let epub = ReaderTemplate.document(
            for: document(kind: .epub),
            includeVoting: false
        )
        XCTAssertFalse(epub.contains("id=\"post-voting\""))
    }
}

@MainActor
final class EAForumChallengeTests: XCTestCase {
    func testVercelChallengesAreClassifiedWithoutScanningSuccessfulContent() {
        XCTAssertTrue(EAForumChallengeBridge.isChallenge(status: 429, text: "{\"data\":{}}"))
        XCTAssertTrue(EAForumChallengeBridge.isChallenge(status: 403, text: "Vercel Security Checkpoint"))
        XCTAssertTrue(EAForumChallengeBridge.isChallenge(status: 503, text: "<html>Just a moment...</html>"))
        XCTAssertTrue(EAForumChallengeBridge.isChallenge(status: 403, text: "{\"error\":{\"code\":\"challenge\"}}"))
        XCTAssertFalse(EAForumChallengeBridge.isChallenge(status: 200, text: "{\"data\":{}}"))
        XCTAssertFalse(EAForumChallengeBridge.isChallenge(
            status: 200,
            text: "{\"data\":{\"title\":\"Just a moment\",\"body\":\"Vercel Security Checkpoint\"}}"
        ))
        XCTAssertFalse(EAForumChallengeBridge.isChallenge(status: 403, text: "{\"errors\":[{\"message\":\"forbidden\"}]}"))
    }
}

final class CommentTreeTests: XCTestCase {
    func testCommentsKeepNestedBranches() throws {
        let json = """
        [
          {"_id":"child","parentCommentId":"root","topLevelCommentId":"root",
           "contents":{"html":"<p>child</p>"},"baseScore":2},
          {"_id":"root","contents":{"html":"<p>root</p>"},"baseScore":5}
        ]
        """
        let comments = try JSONDecoder().decode([LWComment].self, from: Data(json.utf8))
        let html = try HTMLProcessor.commentsBody(comments: comments)
        XCTAssertTrue(html.contains("comment-children"))
        XCTAssertTrue(html.contains("data-depth=\"0\""))
        XCTAssertTrue(html.contains("data-depth=\"1\""))
        XCTAssertTrue(html.contains("<p>root</p>"))
        XCTAssertTrue(html.contains("<p>child</p>"))
    }

    func testCycleStillRendersBothComments() throws {
        let json = """
        [
          {"_id":"a","parentCommentId":"b","contents":{"html":"<p>a</p>"}},
          {"_id":"b","parentCommentId":"a","contents":{"html":"<p>b</p>"}}
        ]
        """
        let comments = try JSONDecoder().decode([LWComment].self, from: Data(json.utf8))
        let html = try HTMLProcessor.commentsBody(comments: comments)
        XCTAssertTrue(html.contains("<p>a</p>"))
        XCTAssertTrue(html.contains("<p>b</p>"))
    }
}
