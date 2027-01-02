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

final class NarrationEstimateTests: XCTestCase {
    func testListeningEstimateUsesSeventyFiveWordsPerMinute() {
        XCTAssertEqual(
            NarrationEstimate.totalDuration(wordCount: 750, readTimeMinutes: nil, speed: 1),
            600,
            accuracy: 0.001
        )
        XCTAssertEqual(
            NarrationEstimate.totalDuration(wordCount: 750, readTimeMinutes: nil, speed: 2),
            300,
            accuracy: 0.001
        )
        XCTAssertEqual(
            NarrationEstimate.totalDuration(wordCount: 0, readTimeMinutes: nil, speed: 1),
            0,
            accuracy: 0.001
        )
    }

    func testReadingTimeIsConvertedProportionallyToListeningTime() {
        // The site reading time is proportional to words at 238 wpm, so five
        // minutes of reading is 5 * 238 / 75 minutes of listening at 1x.
        let expected = 5.0 * 60.0 * NarrationEstimate.readingWordsPerMinute
            / NarrationEstimate.listeningWordsPerMinute
        XCTAssertEqual(
            NarrationEstimate.totalDuration(wordCount: 10_000, readTimeMinutes: 5, speed: 1),
            expected,
            accuracy: 0.001
        )
        XCTAssertEqual(
            NarrationEstimate.totalDuration(wordCount: 10_000, readTimeMinutes: 5, speed: 1.5),
            expected / 1.5,
            accuracy: 0.001
        )
    }

    func testChunkAndChapterEstimatesAreProportionalAndSumToTheTotal() {
        let first = Array(repeating: "alpha", count: 200).joined(separator: " ") + "."
        let second = Array(repeating: "beta", count: 100).joined(separator: " ") + "."
        let plan = NarrationPlanner.plan(
            title: "Title",
            author: "Ada",
            bodyHTML: "<h1>First</h1><p>\(first)</p><h2>Second</h2><p>\(second)</p>",
            plainText: "First\n\n\(first)\n\nSecond\n\n\(second)"
        )

        XCTAssertEqual(plan.chapters.map(\.title), ["First", "Second"])
        XCTAssertEqual(plan.chunks.count, 3)

        let durations = NarrationEstimate.chunkDurations(
            plan: plan,
            readTimeMinutes: nil,
            speed: 1
        )
        let total = NarrationEstimate.totalDuration(
            wordCount: plan.script.wordCount,
            readTimeMinutes: nil,
            speed: 1
        )
        XCTAssertEqual(durations.reduce(0, +), total, accuracy: 0.001)
        for (chunk, duration) in zip(plan.chunks, durations) {
            XCTAssertEqual(
                duration,
                total * Double(chunk.wordCount) / Double(plan.script.wordCount),
                accuracy: 0.001
            )
        }

        let chapterDurations = NarrationEstimate.chapterDurations(
            plan: plan,
            readTimeMinutes: nil,
            speed: 1
        )
        XCTAssertEqual(chapterDurations.count, plan.chapters.count)
        for (chapter, duration) in zip(plan.chapters, chapterDurations) {
            XCTAssertEqual(
                duration,
                total * Double(chapter.wordCount) / Double(plan.script.wordCount),
                accuracy: 0.001
            )
        }

        let fromReadingTime = NarrationEstimate.chunkDurations(
            plan: plan,
            readTimeMinutes: 10,
            speed: 2
        )
        let readingTotal = NarrationEstimate.totalDuration(
            wordCount: plan.script.wordCount,
            readTimeMinutes: 10,
            speed: 2
        )
        XCTAssertEqual(fromReadingTime.reduce(0, +), readingTotal, accuracy: 0.001)
        let ratio = fromReadingTime[1] / max(fromReadingTime[2], 0.001)
        XCTAssertEqual(ratio, Double(plan.chunks[1].wordCount) / Double(plan.chunks[2].wordCount), accuracy: 0.001)
    }
}

final class NarrationChapterTests: XCTestCase {
    func testHeadingsBecomeChaptersWithFullScriptParagraphIndexes() {
        let plan = NarrationPlanner.plan(
            title: "Title",
            author: "Ada",
            bodyHTML: "<p>Lead text.</p><h2>First</h2><p>One two.</p><h3>Second</h3><p>Three four.</p>",
            plainText: "Lead text.\n\nFirst\n\nOne two.\n\nSecond\n\nThree four."
        )

        XCTAssertEqual(plan.chapters.map(\.title), ["First", "Second"])
        XCTAssertEqual(plan.chapters.map(\.level), [2, 3])
        // Title and byline add two paragraphs before the body, so body
        // paragraph 1 ("First") is script paragraph 3.
        XCTAssertEqual(plan.chapters.map(\.headingParagraphIndex), [3, 5])
        XCTAssertEqual(plan.script.paragraphs[3].text, "First")
        XCTAssertEqual(plan.script.paragraphs[5].text, "Second")
        // The lead before the first heading is renderable but is not a chapter.
        XCTAssertEqual(plan.chunks.first?.chapterIndex, nil)
        XCTAssertTrue(plan.chunks.contains { $0.chapterIndex == nil })
    }

    func testArticleWithoutHeadingsHasNoChaptersButStillHasChunks() {
        let plan = NarrationPlanner.plan(
            title: "Title",
            author: "Ada",
            bodyHTML: "<p>One two three.</p><p>Four five six.</p>",
            plainText: "One two three.\n\nFour five six."
        )

        XCTAssertTrue(plan.chapters.isEmpty)
        XCTAssertFalse(plan.chunks.isEmpty)
        XCTAssertTrue(plan.chunks.allSatisfy { $0.chapterIndex == nil })
        XCTAssertTrue(plan.chapters.isEmpty)
    }

    func testNestedHeadingInsideBlockquoteDoesNotInventAChapter() {
        let plan = NarrationPlanner.plan(
            title: "Title",
            author: "",
            bodyHTML: "<p>Lead.</p><blockquote><h2>Quote</h2><p>Inside.</p></blockquote><p>Tail.</p>",
            plainText: "Lead.\n\nQuote Inside.\n\nTail."
        )

        XCTAssertTrue(plan.chapters.isEmpty)
        XCTAssertFalse(plan.chunks.isEmpty)
    }

    func testHeadingInsideAnotherBlockDoesNotSplitTheBlockquote() {
        // The blockquote is one plain-text paragraph (just as the reader
        // renders it); the heading inside must not become a chapter.
        let headings = NarrationChapterExtractor.headings(
            in: "<blockquote><h2>Quote</h2><p>Inside.</p></blockquote>"
        )
        XCTAssertTrue(headings.isEmpty)
    }

    func testPlainTextThatLooksLikeHeadingsDoesNotCreateChapters() {
        // Headings come from real heading elements, not from text that merely
        // looks like a heading.
        let plan = NarrationPlanner.plan(
            title: "Title",
            author: "",
            bodyHTML: "<p># Not a heading</p><p>Body.</p>",
            plainText: "# Not a heading\n\nBody."
        )
        XCTAssertTrue(plan.chapters.isEmpty)
        XCTAssertFalse(plan.chunks.isEmpty)
    }

    func testHeadingExtractionDecodesEntitiesAndStripsInlineMarkup() {
        let headings = NarrationChapterExtractor.headings(
            in: "<h2>A &amp; B <em>Now</em></h2><p>Body</p>"
        )
        XCTAssertEqual(headings.count, 1)
        XCTAssertEqual(headings[0].title, "A & B Now")
        XCTAssertEqual(headings[0].level, 2)
        XCTAssertEqual(headings[0].paragraphIndex, 0)
    }

    func testDuplicateHeadingTextMapsInOrder() {
        let plan = NarrationPlanner.plan(
            title: "Title",
            author: "",
            bodyHTML: "<p>Intro.</p><h2>Intro.</h2><p>Body.</p>",
            plainText: "Intro.\n\nIntro.\n\nBody."
        )
        XCTAssertEqual(plan.chapters.count, 1)
        // Title is paragraph 0; the first body paragraph is paragraph 1, so
        // the heading at body paragraph 1 is script paragraph 2.
        XCTAssertEqual(plan.chapters[0].headingParagraphIndex, 2)
        XCTAssertEqual(plan.script.paragraphs[2].text, "Intro.")
    }

    func testChapterChunkRangesStartOnTheHeadingAndStayContiguous() {
        let words = Array(repeating: "word", count: 120).joined(separator: " ")
        let plan = NarrationPlanner.plan(
            title: "Article",
            author: "",
            bodyHTML: "<h1>One</h1><p>\(words).</p><h2>Two</h2><p>\(words).</p><h2>Three</h2><p>\(words).</p>",
            plainText: "One\n\n\(words).\n\nTwo\n\n\(words).\n\nThree\n\n\(words)."
        )

        XCTAssertEqual(plan.chapters.count, 3)
        for chapter in plan.chapters {
            XCTAssertFalse(chapter.chunkRange.isEmpty)
            XCTAssertTrue(plan.chunks.indices.contains(chapter.chunkRange.lowerBound))
            for index in chapter.chunkRange {
                XCTAssertEqual(plan.chunks[index].chapterIndex, chapter.id)
            }
            let headingSentenceID = plan.script.paragraphs[chapter.headingParagraphIndex].sentences[0].id
            XCTAssertEqual(
                plan.chunks[chapter.chunkRange.lowerBound].sentenceIDs.first,
                headingSentenceID
            )
            XCTAssertEqual(
                chapter.wordCount,
                chapter.chunkRange.reduce(0) { $0 + plan.chunks[$1].wordCount }
            )
        }
        for pair in zip(plan.chapters, plan.chapters.dropFirst()) {
            XCTAssertEqual(pair.0.chunkRange.upperBound, pair.1.chunkRange.lowerBound)
        }
    }

    func testChunksCoverEverySentenceExactlyOnceAndStayBounded() {
        let paragraph = Array(repeating: "sentence", count: 130).joined(separator: " ") + "."
        let html = (0..<4).map { _ in "<p>\(paragraph)</p>" }.joined()
        let plain = (0..<4).map { _ in paragraph }.joined(separator: "\n\n")
        let plan = NarrationPlanner.plan(
            title: "Article",
            author: "",
            bodyHTML: html,
            plainText: plain
        )

        let covered = plan.chunks.flatMap(\.sentenceIDs)
        XCTAssertEqual(covered, plan.script.sentences.map(\.id))
        XCTAssertEqual(Set(covered).count, covered.count)
        for chunk in plan.chunks {
            // 130-word paragraphs stay under the 250-word ceiling; a chunk can
            // be the remainder of a paragraph, so only the ceiling is asserted.
            XCTAssertLessThanOrEqual(chunk.wordCount, NarrationPlanner.maximumChunkWords)
            XCTAssertFalse(chunk.text.isEmpty)
        }
        XCTAssertGreaterThan(plan.chunks.count, 1)
    }
}
