import XCTest
@testable import PosteriorCore

final class RSVPTests: XCTestCase {
    func testTokenizationKeepsPunctuationAndParagraphBoundaries() {
        let tokens = RSVP.tokens(from: "Hello, world. Next\n\nThird.")
        XCTAssertEqual(tokens.map(\.text), ["Hello,", "world.", "Next", "Third."])
        XCTAssertTrue(tokens[0].endsSentence == false)
        XCTAssertTrue(tokens[1].endsSentence)
        XCTAssertFalse(tokens[1].endsParagraph)
        XCTAssertFalse(tokens[2].endsSentence)
        XCTAssertTrue(tokens[2].endsParagraph)
        XCTAssertFalse(tokens[3].endsParagraph)
    }

    func testParagraphEndIsMarkedForEveryNonFinalParagraph() {
        let tokens = RSVP.tokens(from: "Hello, world.\n\nNext.")
        XCTAssertEqual(tokens.map(\.text), ["Hello,", "world.", "Next."])
        XCTAssertTrue(tokens[1].endsParagraph)
        XCTAssertFalse(tokens[2].endsParagraph)
    }

    func testOptimalRecognitionPointBoundaries() {
        XCTAssertEqual(RSVP.optimalRecognitionOffset(for: "I"), 0)
        XCTAssertEqual(RSVP.optimalRecognitionOffset(for: "to"), 1)
        XCTAssertEqual(RSVP.optimalRecognitionOffset(for: "reading"), 2)
        XCTAssertEqual(RSVP.optimalRecognitionOffset(for: "understanding"), 3)
        XCTAssertEqual(RSVP.optimalRecognitionOffset(for: "extraordinarily"), 4)
    }

    func testClampsWPMToProductBounds() {
        XCTAssertEqual(RSVP.clampedWPM(10), 150)
        XCTAssertEqual(RSVP.clampedWPM(2_000), 900)
        XCTAssertEqual(RSVP.clampedWPM(300), 300)
    }

    func testPunctuationAddsPauses() {
        let plain = RSVP.Token(text: "plain", focusIndex: 2, endsSentence: false, endsParagraph: false)
        let sentence = RSVP.Token(text: "end.", focusIndex: 1, endsSentence: true, endsParagraph: false)
        let paragraph = RSVP.Token(text: "end.", focusIndex: 1, endsSentence: true, endsParagraph: true)
        let base = RSVP.interval(for: plain, wpm: 300)
        XCTAssertEqual(base, 0.2, accuracy: 0.000_001)
        XCTAssertEqual(RSVP.interval(for: sentence, wpm: 300), base + 0.35, accuracy: 0.000_001)
        XCTAssertEqual(RSVP.interval(for: paragraph, wpm: 300), base + 0.35 + 0.45, accuracy: 0.000_001)
    }

    func testClausePunctuationAddsASmallerPause() {
        let token = RSVP.Token(text: "however,", focusIndex: 3, endsSentence: false, endsParagraph: false)
        XCTAssertEqual(RSVP.interval(for: token, wpm: 300), 0.2 + 0.15, accuracy: 0.000_001)
    }

    func testEmptyAndWhitespaceOnlyTextProduceNoTokens() {
        XCTAssertTrue(RSVP.tokens(from: "").isEmpty)
        XCTAssertTrue(RSVP.tokens(from: " \n\n \t ").isEmpty)
    }

    func testUnicodeWordsKeepTheirGraphemeOffsets() {
        let tokens = RSVP.tokens(from: "naïve café Ελληνικά")
        XCTAssertEqual(tokens.map(\.text), ["naïve", "café", "Ελληνικά"])
        XCTAssertEqual(tokens[0].focusIndex, 1)
        XCTAssertEqual(tokens[1].focusIndex, 1)
    }

    func testTotalDurationSumsTheSameIntervals() {
        let tokens = RSVP.tokens(from: "one two. three\n\nfour")
        let expected = tokens.reduce(0) { $0 + RSVP.interval(for: $1, wpm: 420) }
        XCTAssertEqual(RSVP.totalDuration(for: tokens, wpm: 420), expected, accuracy: 0.000_001)
    }
}
