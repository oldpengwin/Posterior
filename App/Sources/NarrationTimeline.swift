import Foundation
import PosteriorCore

/// Maps one rendered narration file's elapsed time back to the script's
/// sentences and words. The audio has a real duration; the boundaries inside it
/// are apportioned by text length and punctuation, because speech itself does
/// not expose word timestamps for a rendered file.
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

    static func build(script: NarrationScript, duration: TimeInterval) -> NarrationTimeline {
        guard duration > 0, !script.sentences.isEmpty else {
            return NarrationTimeline(sentences: [], duration: max(0, duration))
        }

        struct WeightedSentence {
            let sentence: NarrationSentence
            let weight: Double
        }

        var weighted: [WeightedSentence] = []
        for paragraph in script.paragraphs {
            for (offset, sentence) in paragraph.sentences.enumerated() {
                let paragraphPause = offset == paragraph.sentences.count - 1 ? 8.0 : 0
                weighted.append(WeightedSentence(
                    sentence: sentence,
                    weight: weight(for: sentence.text) + paragraphPause
                ))
            }
        }

        let totalWeight = weighted.reduce(0) { $0 + $1.weight }
        guard totalWeight > 0 else {
            return NarrationTimeline(sentences: [], duration: duration)
        }

        var result: [TimedSentence] = []
        var elapsedWeight = 0.0
        for item in weighted {
            let start = duration * elapsedWeight / totalWeight
            elapsedWeight += item.weight
            let end = duration * elapsedWeight / totalWeight
            result.append(TimedSentence(
                id: item.sentence.id,
                paragraphIndex: item.sentence.paragraphIndex,
                text: item.sentence.text,
                start: start,
                end: max(start, end),
                words: timedWords(in: item.sentence.text, start: start, end: end)
            ))
        }
        return NarrationTimeline(sentences: result, duration: duration)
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
