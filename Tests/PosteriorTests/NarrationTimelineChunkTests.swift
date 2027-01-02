import XCTest
import PosteriorCore
@testable import Posterior

final class NarrationTimelineChunkTests: XCTestCase {
    private func planWithChapters() -> NarrationPlan {
        NarrationPlanner.plan(
            title: "Title",
            author: "",
            bodyHTML: "<h2>One</h2><p>First body sentence.</p><h2>Two</h2><p>Second body sentence.</p>",
            plainText: "One\n\nFirst body sentence.\n\nTwo\n\nSecond body sentence."
        )
    }

    func testChunkTimelineUsesPerChunkDurationsAndExposesGlobalChunkStarts() {
        let plan = planWithChapters()
        XCTAssertEqual(plan.chapters.count, 2)
        let durations: [TimeInterval] = plan.chunks.indices.map { 10 + Double($0) }
        let timeline = NarrationTimeline.build(
            script: plan.script,
            chunks: plan.chunks,
            chunkDurations: durations
        )

        XCTAssertEqual(timeline.duration, durations.reduce(0, +), accuracy: 0.001)
        XCTAssertEqual(
            timeline.sentences.map(\.id),
            plan.script.sentences.map(\.id)
        )
        for (index, duration) in durations.enumerated() {
            XCTAssertEqual(
                timeline.chunkStart(at: index),
                durations.prefix(index).reduce(0, +),
                accuracy: 0.001
            )
            XCTAssertEqual(timeline.chunkDuration(at: index), duration, accuracy: 0.001)
            XCTAssertEqual(
                timeline.chunkIndex(at: timeline.chunkStart(at: index) + 0.001),
                index
            )
        }
    }

    func testChapterStartResolvesToTheHeadingSentence() {
        let plan = planWithChapters()
        let durations: [TimeInterval] = plan.chunks.indices.map { 10 + Double($0) }
        let timeline = NarrationTimeline.build(
            script: plan.script,
            chunks: plan.chunks,
            chunkDurations: durations
        )

        for chapter in plan.chapters {
            let start = timeline.chunkStart(at: chapter.chunkRange.lowerBound)
            let headingSentenceID = plan.script.paragraphs[chapter.headingParagraphIndex].sentences[0].id
            XCTAssertEqual(
                timeline.sentence(at: start + 0.001)?.id,
                headingSentenceID
            )
        }
    }

    func testReplacingAnEstimateWithARealDurationShiftsLaterChunks() {
        let plan = planWithChapters()
        let estimates: [TimeInterval] = plan.chunks.indices.map { 10 + Double($0) }
        let estimated = NarrationTimeline.build(
            script: plan.script,
            chunks: plan.chunks,
            chunkDurations: estimates
        )

        var rendered = estimates
        rendered[0] += 5
        let updated = NarrationTimeline.build(
            script: plan.script,
            chunks: plan.chunks,
            chunkDurations: rendered
        )

        XCTAssertEqual(
            updated.chunkStart(at: 1),
            estimated.chunkStart(at: 1) + 5,
            accuracy: 0.001
        )
        XCTAssertEqual(
            updated.duration,
            estimated.duration + 5,
            accuracy: 0.001
        )
    }
}
