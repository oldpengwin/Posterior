import XCTest
import PosteriorCore
@testable import Posterior

final class NarrationScrubPreviewTests: XCTestCase {
    private func planWithChapters() -> NarrationPlan {
        NarrationPlanner.plan(
            title: "Title",
            author: "",
            bodyHTML: "<h2>One</h2><p>First body sentence.</p><h2>Two</h2><p>Second body sentence.</p>",
            plainText: "One\n\nFirst body sentence.\n\nTwo\n\nSecond body sentence."
        )
    }

    private func timeline(
        for plan: NarrationPlan,
        durations: [TimeInterval]
    ) -> NarrationTimeline {
        NarrationTimeline.build(
            script: plan.script,
            chunks: plan.chunks,
            chunkDurations: durations
        )
    }

    func testTargetInsideAChapterCarriesChapterMetadataAndFocusedSentence() {
        let plan = planWithChapters()
        let durations: [TimeInterval] = plan.chunks.indices.map { 5 + Double($0) * 5 }
        let built = timeline(for: plan, durations: durations)

        let secondChapter = plan.chapters[1]
        let target = built.chunkStart(at: secondChapter.chunkRange.lowerBound) + 0.001
        let preview = built.scrubPreview(
            at: target,
            script: plan.script,
            chapters: plan.chapters
        )

        XCTAssertNotNil(preview)
        XCTAssertEqual(preview?.chapterID, secondChapter.id)
        XCTAssertEqual(preview?.chapterOrdinal, 2)
        XCTAssertEqual(preview?.chapterTitle, "Two")
        XCTAssertEqual(preview?.chapterCount, 2)
        let headingSentence = plan.script.paragraphs[secondChapter.headingParagraphIndex].sentences[0]
        XCTAssertEqual(preview?.focusRowID, headingSentence.id)
        XCTAssertTrue(preview?.rows.contains { $0.id == headingSentence.id } ?? false)

        let headingRow = preview?.rows.first { $0.id == headingSentence.id }
        XCTAssertEqual(headingRow?.isHeading, true)
        XCTAssertEqual(headingRow?.isSectionStart, true)
        XCTAssertEqual(headingRow?.chapterID, secondChapter.id)
        XCTAssertEqual(headingRow?.chapterOrdinal, 2)
    }

    func testTargetInTheLeadDoesNotInventAChapter() {
        let plan = planWithChapters()
        let durations: [TimeInterval] = plan.chunks.indices.map { 5 + Double($0) * 5 }
        let built = timeline(for: plan, durations: durations)

        let preview = built.scrubPreview(
            at: 1,
            script: plan.script,
            chapters: plan.chapters
        )

        XCTAssertNotNil(preview)
        XCTAssertEqual(preview?.chapterCount, 2)
        XCTAssertNil(preview?.chapterID)
        XCTAssertNil(preview?.chapterOrdinal)
        XCTAssertNil(preview?.chapterTitle)
    }

    func testRowsAreBoundedAroundTheTargetAndScrollToTheFocusedSentence() {
        let plan = planWithChapters()
        let durations: [TimeInterval] = plan.chunks.indices.map { 5 + Double($0) * 5 }
        let built = timeline(for: plan, durations: durations)
        let lastSentence = plan.script.sentences.last!

        let preview = built.scrubPreview(
            at: built.duration + 100,
            script: plan.script,
            chapters: plan.chapters,
            before: 1,
            after: 1
        )

        XCTAssertEqual(preview?.focusRowID, lastSentence.id)
        XCTAssertEqual(preview?.rows.last?.id, lastSentence.id)
        // `before` + focus + `after`, clipped to the end of the script.
        XCTAssertEqual(preview?.rows.count, 2)
    }

    func testNegativeAndNonFiniteTargetsResolveToTheFirstSentence() {
        let plan = planWithChapters()
        let durations: [TimeInterval] = plan.chunks.indices.map { 5 + Double($0) * 5 }
        let built = timeline(for: plan, durations: durations)
        let firstSentence = plan.script.sentences[0]

        XCTAssertEqual(
            built.scrubPreview(at: -10, script: plan.script, chapters: plan.chapters)?.focusRowID,
            firstSentence.id
        )
        XCTAssertEqual(
            built.scrubPreview(at: .nan, script: plan.script, chapters: plan.chapters)?.focusRowID,
            firstSentence.id
        )
        XCTAssertEqual(
            built.scrubPreview(at: .infinity, script: plan.script, chapters: plan.chapters)?.focusRowID,
            firstSentence.id
        )
    }

    func testArticleWithoutHeadingsProducesNoSectionMarks() {
        let plan = NarrationPlanner.plan(
            title: "Title",
            author: "",
            bodyHTML: "<p>One two three.</p><p>Four five six.</p>",
            plainText: "One two three.\n\nFour five six."
        )
        XCTAssertTrue(plan.chapters.isEmpty)
        let built = timeline(for: plan, durations: plan.chunks.map { _ in 10 })

        let preview = built.scrubPreview(
            at: 5,
            script: plan.script,
            chapters: plan.chapters
        )

        XCTAssertNotNil(preview)
        XCTAssertEqual(preview?.chapterCount, 0)
        XCTAssertNil(preview?.chapterID)
        XCTAssertNil(preview?.chapterOrdinal)
        XCTAssertTrue(preview?.rows.allSatisfy { !$0.isHeading } ?? false)
        XCTAssertTrue(preview?.rows.allSatisfy { !$0.isSectionStart } ?? false)
        XCTAssertTrue(preview?.rows.allSatisfy { $0.chapterID == nil } ?? false)
    }

    func testEmptyScriptHasNoPreview() {
        let empty = NarrationScript(paragraphs: [])
        let timeline = NarrationTimeline(sentences: [], duration: 0)

        XCTAssertNil(timeline.scrubPreview(at: 0, script: empty, chapters: []))
    }

    func testScrubTargetClampsToTheAvailableDuration() {
        XCTAssertEqual(NarrationTimeline.clampedScrubTime(-3, duration: 12), 0)
        XCTAssertEqual(NarrationTimeline.clampedScrubTime(5, duration: 12), 5)
        XCTAssertEqual(NarrationTimeline.clampedScrubTime(40, duration: 12), 12)
        XCTAssertEqual(NarrationTimeline.clampedScrubTime(.nan, duration: 12), 0)
        XCTAssertEqual(NarrationTimeline.clampedScrubTime(.infinity, duration: 12), 0)
        XCTAssertEqual(NarrationTimeline.clampedScrubTime(5, duration: -1), 0)
    }
}

final class NarrationChapterScrollSnapTests: XCTestCase {
    func testEnteringAChapterSnapsThenHoldsBeforeFollowing() {
        var snap = NarrationChapterScrollSnap(holdDuration: 1)
        snap.prime(chapterID: nil)

        XCTAssertEqual(snap.update(chapterID: 0, now: 10), .snap)
        XCTAssertFalse(snap.allowsFollow(at: 10.5))
        XCTAssertEqual(snap.update(chapterID: 0, now: 10.5), .hold)
        XCTAssertTrue(snap.allowsFollow(at: 11))
        XCTAssertEqual(snap.update(chapterID: 0, now: 11), .follow)
    }

    func testPrimingMidChapterDoesNotYankToTheSectionStart() {
        var snap = NarrationChapterScrollSnap(holdDuration: 1)
        snap.prime(chapterID: 3)

        XCTAssertEqual(snap.update(chapterID: 3, now: 0), .follow)
        XCTAssertTrue(snap.allowsFollow(at: 0))
    }

    func testReturningToTheLeadCancelsTheHold() {
        var snap = NarrationChapterScrollSnap(holdDuration: 1)
        snap.prime(chapterID: nil)
        XCTAssertEqual(snap.update(chapterID: 1, now: 5), .snap)

        XCTAssertEqual(snap.update(chapterID: nil, now: 5.2), .follow)
        XCTAssertTrue(snap.allowsFollow(at: 5.2))
    }

    func testANewChapterRestartsTheHold() {
        var snap = NarrationChapterScrollSnap(holdDuration: 1)
        snap.prime(chapterID: 0)
        XCTAssertEqual(snap.update(chapterID: 0, now: 0.2), .follow)
        XCTAssertEqual(snap.update(chapterID: 1, now: 4), .snap)

        // A second notification for the same chapter while holding is a hold,
        // not a second snap.
        XCTAssertEqual(snap.update(chapterID: 1, now: 4.3), .hold)
        XCTAssertEqual(snap.update(chapterID: 1, now: 5.2), .follow)
    }

    func testZeroLengthHoldFollowsImmediately() {
        var snap = NarrationChapterScrollSnap(holdDuration: 0)
        snap.prime(chapterID: nil)
        XCTAssertEqual(snap.update(chapterID: 2, now: 1), .snap)
        XCTAssertTrue(snap.allowsFollow(at: 1))
        XCTAssertEqual(snap.update(chapterID: 2, now: 1), .follow)
    }
}
