import Foundation
import PosteriorCore

/// Maps narration elapsed time back to the script's sentences and words. With
/// procedural rendering each chunk has its own real duration; the boundaries
/// inside a chunk are apportioned by text length and punctuation because speech
/// itself does not expose word timestamps for a rendered file. Chunk start times
/// are kept so the controller can expose a global timeline even while later
/// chunks are still only estimated.
struct NarrationTimeline: Sendable {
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
        guard time > first.start else { return first }
        return sentence.words.last { $0.start <= time } ?? sentence.words.last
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
