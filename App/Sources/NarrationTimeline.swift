import Foundation
import PosteriorCore

/// Maps narration elapsed time back to the script's sentences and words. With
/// procedural rendering each chunk has its own real duration; the boundaries
/// inside a chunk are apportioned by text length and punctuation because speech
/// itself does not expose word timestamps for a rendered file. Chunk start times
/// are kept so the controller can expose a global timeline even while later
/// chunks are still only estimated.
struct NarrationTimeline: Sendable {
    /// How far ahead of the spoken moment the word-highlight range is resolved.
    /// The player progress sampler ticks at 10 Hz while narration is speaking,
    /// so without a lead the highlight can arrive a full tick after the word
    /// has started. This one-tick lead switches it just before the next word is
    /// heard. The lookup is sentence-scoped, so the lead never pulls in a word
    /// from the next sentence or jumps a sentence boundary.
    static let wordHighlightLead: TimeInterval = 0.1

    struct TimedWord: Sendable {
        let text: String
        let range: NSRange
        let start: TimeInterval
        let end: TimeInterval
    }

    struct TimedSentence: Sendable {
        let id: Int
        let paragraphIndex: Int
        let text: String
        let start: TimeInterval
        let end: TimeInterval
        let words: [TimedWord]
    }

    let sentences: [TimedSentence]
    let duration: TimeInterval
    let chunkStarts: [TimeInterval]
    let chunkDurations: [TimeInterval]

    init(
        sentences: [TimedSentence],
        duration: TimeInterval,
        chunkStarts: [TimeInterval] = [],
        chunkDurations: [TimeInterval] = []
    ) {
        self.sentences = sentences
        self.duration = duration
        self.chunkStarts = chunkStarts
        self.chunkDurations = chunkDurations
    }

    var isEmpty: Bool { sentences.isEmpty }

    func sentence(at time: TimeInterval) -> TimedSentence? {
        guard let first = sentences.first else { return nil }
        guard time > first.start else { return first }
        for sentence in sentences where sentence.start <= time {
            let candidate = sentence
            if time < candidate.end || sentence.id == sentences.last?.id {
                return candidate
            }
        }
        return sentences.last
    }

    func word(at time: TimeInterval, in sentence: TimedSentence) -> TimedWord? {
        guard let first = sentence.words.first else { return nil }
        let target = time + Self.wordHighlightLead
        guard target > first.start else { return first }
        return sentence.words.last { $0.start <= target } ?? sentence.words.last
    }

    /// Chunk containing a global time. `nil` only for a whole-script timeline
    /// built without chunk information.
    func chunkIndex(at time: TimeInterval) -> Int? {
        guard !chunkStarts.isEmpty else { return nil }
        let clamped = min(max(time, 0), max(duration, 0))
        var low = 0
        var high = chunkStarts.count - 1
        var answer = 0
        while low <= high {
            let middle = (low + high) / 2
            if chunkStarts[middle] <= clamped {
                answer = middle
                low = middle + 1
            } else {
                high = middle - 1
            }
        }
        return answer
    }

    func chunkStart(at index: Int) -> TimeInterval {
        chunkStarts.indices.contains(index) ? chunkStarts[index] : 0
    }

    func chunkDuration(at index: Int) -> TimeInterval {
        chunkDurations.indices.contains(index) ? chunkDurations[index] : 0
    }

    /// The whole-script builder kept for callers and tests that have one audio
    /// file rather than a per-chunk timeline.
    static func build(script: NarrationScript, duration: TimeInterval) -> NarrationTimeline {
        guard duration > 0, !script.sentences.isEmpty else {
            return NarrationTimeline(sentences: [], duration: max(0, duration))
        }
        let lastSentenceIDs = Set(script.paragraphs.compactMap { $0.sentences.last?.id })
        return NarrationTimeline(
            sentences: timedSentences(
                script.sentences,
                lastSentenceIDs: lastSentenceIDs,
                start: 0,
                duration: duration
            ),
            duration: duration
        )
    }

    /// Builds a global timeline from the chunk under the play head plus the
    /// estimated (or rendered) durations of every other chunk. Sentence timing
    /// inside a chunk is exact relative to that chunk's real duration.
    static func build(
        script: NarrationScript,
        chunks: [NarrationChunk],
        chunkDurations: [TimeInterval]
    ) -> NarrationTimeline {
        guard !script.sentences.isEmpty, !chunks.isEmpty else {
            let total = chunkDurations.reduce(0, +)
            return build(script: script, duration: total)
        }

        let lastSentenceIDs = Set(script.paragraphs.compactMap { $0.sentences.last?.id })
        let sentenceByID = Dictionary(
            script.sentences.map { ($0.id, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        var timed: [TimedSentence] = []
        var starts: [TimeInterval] = []
        var durations: [TimeInterval] = []
        var elapsed: TimeInterval = 0

        for (index, chunk) in chunks.enumerated() {
            let duration = chunkDurations.indices.contains(index)
                ? max(0, chunkDurations[index])
                : 0
            starts.append(elapsed)
            durations.append(duration)
            let chunkSentences = chunk.sentenceIDs.compactMap { sentenceByID[$0] }
            timed += timedSentences(
                chunkSentences,
                lastSentenceIDs: lastSentenceIDs,
                start: elapsed,
                duration: duration
            )
            elapsed += duration
        }

        return NarrationTimeline(
            sentences: timed,
            duration: elapsed,
            chunkStarts: starts,
            chunkDurations: durations
        )
    }

    private static func timedSentences(
        _ sentences: [NarrationSentence],
        lastSentenceIDs: Set<Int>,
        start: TimeInterval,
        duration: TimeInterval
    ) -> [TimedSentence] {
        guard duration > 0, !sentences.isEmpty else { return [] }

        struct WeightedSentence {
            let sentence: NarrationSentence
            let weight: Double
        }

        let weighted = sentences.map { sentence in
            let paragraphPause = lastSentenceIDs.contains(sentence.id) ? 8.0 : 0
            return WeightedSentence(
                sentence: sentence,
                weight: weight(for: sentence.text) + paragraphPause
            )
        }

        let totalWeight = weighted.reduce(0) { $0 + $1.weight }
        guard totalWeight > 0 else { return [] }

        var result: [TimedSentence] = []
        var elapsedWeight = 0.0
        for item in weighted {
            let localStart = duration * elapsedWeight / totalWeight
            elapsedWeight += item.weight
            let localEnd = max(localStart, duration * elapsedWeight / totalWeight)
            result.append(TimedSentence(
                id: item.sentence.id,
                paragraphIndex: item.sentence.paragraphIndex,
                text: item.sentence.text,
                start: start + localStart,
                end: start + localEnd,
                words: timedWords(
                    in: item.sentence.text,
                    start: start + localStart,
                    end: start + localEnd
                )
            ))
        }
        return result
    }

    private static func timedWords(
        in text: String,
        start: TimeInterval,
        end: TimeInterval
    ) -> [TimedWord] {
        let tokens = wordTokens(in: text)
        guard !tokens.isEmpty else { return [] }
        let weights = tokens.map { token in
            max(1, Double(token.text.count) + punctuationPause(for: token.text))
        }
        let totalWeight = weights.reduce(0, +)
        var elapsed = 0.0
        return zip(tokens, weights).map { (token, weight) in
            let wordStart = start + (end - start) * elapsed / totalWeight
            elapsed += weight
            let wordEnd = start + (end - start) * elapsed / totalWeight
            return TimedWord(
                text: token.text,
                range: token.range,
                start: wordStart,
                end: max(wordStart, wordEnd)
            )
        }
    }

    private static func wordTokens(in text: String) -> [(text: String, range: NSRange)] {
        var tokens: [(text: String, range: NSRange)] = []
        text.enumerateSubstrings(
            in: text.startIndex..<text.endIndex,
            options: [.byWords]
        ) { substring, range, _, _ in
            guard let substring, !substring.isEmpty else { return }
            tokens.append((substring, NSRange(range, in: text)))
        }
        return tokens
    }

    private static func punctuationPause(for word: String) -> Double {
        let trimmed = word.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        return Double(trimmed.count) * 0.35
    }

    private static func weight(for text: String) -> Double {
        let scalars = text.unicodeScalars
        var weight = Double(scalars.count)
        for scalar in scalars {
            switch scalar {
            case ".", "!", "?", "…", "。", "！", "？":
                weight += 5
            case ",", ";", ":", "—":
                weight += 2
            default:
                break
            }
        }
        return max(1, weight)
    }
}

// MARK: - Scrub preview

/// A compact, caption-like window of the spoken script around a scrub target.
/// Rows are sentences so the preview can scroll as the target moves; a real
/// chapter heading keeps its section mark. Articles with no headings produce
/// `chapterCount == 0` and no section marks at all.
struct NarrationScrubPreview: Equatable, Sendable {
    struct Row: Identifiable, Equatable, Sendable {
        let id: Int
        let text: String
        /// The chapter this row belongs to when the row is a heading sentence.
        let chapterID: Int?
        let chapterOrdinal: Int?
        let isHeading: Bool
        /// True only for the first sentence of a chapter's heading paragraph.
        let isSectionStart: Bool
    }

    let rows: [Row]
    let focusRowID: Int?
    let chapterID: Int?
    let chapterOrdinal: Int?
    let chapterCount: Int
    let chapterTitle: String?
}

extension NarrationTimeline {
    /// Clamps a scrub target to the article's current global duration. Keeping
    /// this one rule in one place stops the preview and the committed seek from
    /// disagreeing at either end of the bar.
    static func clampedScrubTime(
        _ seconds: TimeInterval,
        duration: TimeInterval
    ) -> TimeInterval {
        let safeDuration = max(duration, 0)
        let finite = seconds.isFinite ? seconds : 0
        return min(max(finite, 0), safeDuration)
    }

    func scrubPreview(
        at time: TimeInterval,
        script: NarrationScript,
        chapters: [NarrationChapter],
        before: Int = 2,
        after: Int = 4
    ) -> NarrationScrubPreview? {
        let all = script.sentences
        guard !all.isEmpty else { return nil }

        let target = NarrationTimeline.clampedScrubTime(time, duration: duration)
        let focusIndex: Int
        if let focused = sentence(at: target),
           let index = all.firstIndex(where: { $0.id == focused.id }) {
            focusIndex = index
        } else {
            focusIndex = 0
        }
        let focus = all[focusIndex]

        let ordinalByChapterID = Dictionary(
            chapters.enumerated().map { ($0.element.id, $0.offset + 1) },
            uniquingKeysWith: { first, _ in first }
        )
        let headingByParagraph = Dictionary(
            chapters.map { ($0.headingParagraphIndex, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        // The last real heading at or before the focus sentence is the current
        // chapter. A target in the title/byline/lead stays outside every
        // chapter, so the preview never invents one.
        let currentChapter = chapters
            .filter { $0.headingParagraphIndex <= focus.paragraphIndex }
            .max { $0.headingParagraphIndex < $1.headingParagraphIndex }

        let lower = max(0, focusIndex - max(before, 0))
        let upper = min(all.count - 1, focusIndex + max(after, 0))
        guard lower <= upper else { return nil }

        let rows = all[lower...upper].map { sentence -> NarrationScrubPreview.Row in
            let heading = headingByParagraph[sentence.paragraphIndex]
            let firstSentenceID = script.paragraphs.indices.contains(sentence.paragraphIndex)
                ? script.paragraphs[sentence.paragraphIndex].sentences.first?.id
                : nil
            return NarrationScrubPreview.Row(
                id: sentence.id,
                text: sentence.text,
                chapterID: heading?.id,
                chapterOrdinal: heading.flatMap { ordinalByChapterID[$0.id] },
                isHeading: heading != nil,
                isSectionStart: heading != nil && firstSentenceID == sentence.id
            )
        }

        return NarrationScrubPreview(
            rows: rows,
            focusRowID: focus.id,
            chapterID: currentChapter?.id,
            chapterOrdinal: currentChapter.flatMap { ordinalByChapterID[$0.id] },
            chapterCount: chapters.count,
            chapterTitle: currentChapter?.title
        )
    }
}

// MARK: - Chapter-start scroll snapping

/// The Follow view's chapter-entry snap state. Pure and clock-injected so the
/// snap/hold/follow transitions can be tested without SwiftUI: the view hands
/// it a timestamp whenever the current chapter or paragraph changes.
struct NarrationChapterScrollSnap: Equatable, Sendable {
    enum Action: Equatable, Sendable {
        /// Scroll to the chapter heading and start the hold.
        case snap
        /// Inside the post-snap hold: suppress follow scrolling.
        case hold
        /// No snap and no hold: follow the current paragraph.
        case follow
    }

    private(set) var chapterID: Int?
    private(set) var holdUntil: TimeInterval
    /// The chapter whose start has already been re-asserted once its entry
    /// hold ended. Keeping this per chapter is what makes the settle step
    /// repeat for every chapter instead of firing only at launch.
    private(set) var settledChapterID: Int?
    let holdDuration: TimeInterval

    init(holdDuration: TimeInterval = 1.0) {
        self.holdDuration = max(holdDuration, 0)
        self.holdUntil = -Double.greatestFiniteMagnitude
    }

    /// Records the chapter already on screen when the view appears. Only a
    /// later change of chapter snaps, so opening mid-chapter does not yank the
    /// reader to the section start. The current chapter is also treated as
    /// already settled: appearing mid-chapter must not schedule a heading
    /// fetch-up either.
    mutating func prime(chapterID: Int?) {
        self.chapterID = chapterID
        holdUntil = -Double.greatestFiniteMagnitude
        settledChapterID = chapterID
    }

    /// Called for a chapter notification. A changed chapter always snaps,
    /// including one that arrives while the previous chapter's hold is still
    /// running; the hold restarts for the new chapter.
    @discardableResult
    mutating func update(chapterID newValue: Int?, now: TimeInterval) -> Action {
        guard newValue != chapterID else {
            return now < holdUntil ? .hold : .follow
        }
        chapterID = newValue
        settledChapterID = nil
        guard newValue != nil else {
            // The lead before the first heading is not a chapter; follow it
            // normally and never show a section mark for it.
            holdUntil = -Double.greatestFiniteMagnitude
            return .follow
        }
        holdUntil = now + holdDuration
        return .snap
    }

    /// The action to take when the paragraph under the play head changes.
    /// After the entry hold expires, the chapter start is re-asserted with one
    /// `.snap` before `.follow` resumes smooth tracking. That settle pass is
    /// what recovers the heading when the first scroll was missed, when the
    /// reader scrolled away during the hold, or when the hold was still active
    /// on the previous chapter. It is emitted once per chapter.
    @discardableResult
    mutating func followAction(at now: TimeInterval) -> Action {
        guard let chapterID else { return .follow }
        if now < holdUntil { return .hold }
        guard settledChapterID != chapterID else { return .follow }
        settledChapterID = chapterID
        return .snap
    }

    func allowsFollow(at now: TimeInterval) -> Bool {
        now >= holdUntil
    }
}
