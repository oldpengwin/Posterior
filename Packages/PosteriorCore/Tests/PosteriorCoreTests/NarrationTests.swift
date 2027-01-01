import XCTest
@testable import PosteriorCore

final class NarrationTests: XCTestCase {
    func testParagraphsAndSentencesAreStableAndOrdered() {
        let script = NarrationScript.segment("First sentence. Second sentence!\n\nThird paragraph?")
        XCTAssertEqual(script.paragraphs.count, 2)
        XCTAssertEqual(script.paragraphs[0].sentences.map(\.text), ["First sentence.", "Second sentence!"])
        XCTAssertEqual(script.paragraphs[1].sentences.map(\.text), ["Third paragraph?"])
        XCTAssertEqual(script.sentences.map(\.id), [0, 1, 2])
        XCTAssertEqual(script.paragraphs[1].sentences[0].paragraphIndex, 1)
    }

    func testWhitespaceIsNormalizedWithoutChangingSentenceText() {
        let script = NarrationScript.segment("  One   sentence.\n\n\n  Two\tmore  sentences.  ")
        XCTAssertEqual(script.paragraphs.map(\.text), ["One sentence.", "Two more sentences."])
    }

    func testRangeInParagraphResolvesToTheSentence() {
        let script = NarrationScript.segment("Alpha. Beta gamma.")
        let paragraph = script.paragraphs[0]
        let sentence = paragraph.sentences[1]
        let ns = paragraph.text as NSString
        XCTAssertEqual(ns.substring(with: sentence.rangeInParagraph), "Beta gamma.")
    }

    func testNavigationHelpersRefuseToInventNeighbours() {
        let script = NarrationScript.segment("One. Two. Three.")
        XCTAssertNil(script.previousSentence(before: 0))
        XCTAssertNil(script.nextSentence(after: 2))
        XCTAssertEqual(script.previousSentence(before: 2)?.text, "Two.")
        XCTAssertEqual(script.nextSentence(after: 1)?.text, "Three.")
    }

    func testPlainTextAndWordCount() {
        let script = NarrationScript.segment("One two.\n\nThree four five.")
        XCTAssertEqual(script.plainText, "One two.\n\nThree four five.")
        XCTAssertEqual(script.wordCount, 5)
        XCTAssertEqual(script.totalSentenceCount, 2)
    }

    func testEmptyInputProducesEmptyScript() {
        let script = NarrationScript.segment(" \n\n ")
        XCTAssertTrue(script.paragraphs.isEmpty)
        XCTAssertTrue(script.sentences.isEmpty)
        XCTAssertEqual(script.wordCount, 0)
    }

    func testParagraphWithNoSentenceBreakpointStillSpeaks() {
        let script = NarrationScript.segment("singleword")
        XCTAssertEqual(script.paragraphs.count, 1)
        XCTAssertEqual(script.sentences.map(\.text), ["singleword"])
        XCTAssertEqual(script.sentences[0].rangeInParagraph, NSRange(location: 0, length: 10))
    }

    func testCommonAbbreviationsDoNotEndSentences() {
        let script = NarrationScript.segment("Dr. Smith met J. R. R. Tolkien. They spoke.")
        XCTAssertEqual(script.sentences.map(\.text), [
            "Dr. Smith met J. R. R. Tolkien.",
            "They spoke.",
        ])
    }

    func testDecimalsDoNotEndSentences() {
        let script = NarrationScript.segment("Pi is 3.14 roughly. Next sentence.")
        XCTAssertEqual(script.sentences.map(\.text), ["Pi is 3.14 roughly.", "Next sentence."])
    }

    func testRTLAndNonBMPDoNotProduceOutOfBoundsRanges() {
        let script = NarrationScript.segment("שלום עולם. سلام دنیا! 😀 Done.")
        for sentence in script.sentences {
            for paragraph in script.paragraphs where paragraph.id == sentence.paragraphIndex {
                let ns = paragraph.text as NSString
                XCTAssertLessThanOrEqual(sentence.rangeInParagraph.location + sentence.rangeInParagraph.length, ns.length)
                XCTAssertEqual(ns.substring(with: sentence.rangeInParagraph), sentence.text)
            }
        }
    }

    func testParagraphIndexesStayContiguousWhenBlankParagraphsAreDropped() {
        let script = NarrationScript.segment("\n\nLead.\n\n\n\nSecond.")
        XCTAssertEqual(script.paragraphs.map(\.id), [0, 1])
        XCTAssertEqual(script.sentences.map(\.paragraphIndex), [0, 1])
    }
}
