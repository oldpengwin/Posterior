import Foundation

public enum RSVP {
    public static let wpmRange = 150...900
    public static let defaultWPM = 300

    public struct Token: Sendable, Equatable {
        public let text: String
        public let focusIndex: Int
        public let endsSentence: Bool
        public let endsParagraph: Bool

        public init(text: String, focusIndex: Int, endsSentence: Bool, endsParagraph: Bool) {
            self.text = text
            self.focusIndex = focusIndex
            self.endsSentence = endsSentence
            self.endsParagraph = endsParagraph
        }
    }

    /// Splits text into presentation tokens. A token keeps its attached
    /// punctuation, so "idea," is one fixation and the pause rule can see it.
    public static func tokens(from text: String) -> [Token] {
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n")
        let paragraphs = normalized.components(separatedBy: "\n\n")
        var tokens: [Token] = []

        for (paragraphIndex, rawParagraph) in paragraphs.enumerated() {
            let words = rawParagraph.split(whereSeparator: \.isWhitespace).map(String.init)
            guard !words.isEmpty else { continue }
            for (wordIndex, word) in words.enumerated() {
                let isLastWord = wordIndex == words.count - 1
                let isLastParagraph = paragraphIndex == paragraphs.count - 1
                let sentence = endsSentence(word)
                tokens.append(Token(
                    text: word,
                    focusIndex: optimalRecognitionOffset(for: word),
                    endsSentence: sentence,
                    endsParagraph: isLastWord && !isLastParagraph
                ))
            }
        }
        return tokens
    }

    public static func optimalRecognitionOffset(for word: String) -> Int {
        let count = word.count
        switch count {
        case 0...1: return 0
        case 2...5: return 1
        case 6...9: return 2
        case 10...13: return 3
        default: return min(4, max(0, count - 1))
        }
    }

    public static func clampedWPM(_ wpm: Int) -> Int {
        min(max(wpm, wpmRange.lowerBound), wpmRange.upperBound)
    }

    /// The slider reads as words per minute, so the base interval is 60/wpm.
    /// Punctuation and paragraph pauses are added on top, which is why the
    /// effective rate is slightly below the displayed number.
    public static func interval(for token: Token, wpm: Int) -> TimeInterval {
        let base = 60.0 / Double(clampedWPM(wpm))
        let punctuation: TimeInterval
        if token.endsSentence {
            punctuation = 0.35
        } else if endsWithClausePunctuation(token.text) {
            punctuation = 0.15
        } else {
            punctuation = 0
        }
        let paragraph: TimeInterval = token.endsParagraph ? 0.45 : 0
        return base + punctuation + paragraph
    }

    public static func totalDuration(for tokens: [Token], wpm: Int) -> TimeInterval {
        tokens.reduce(0) { $0 + interval(for: $1, wpm: wpm) }
    }

    private static func endsSentence(_ word: String) -> Bool {
        let last = lastSignificantCharacter(in: word)
        return last == "." || last == "!" || last == "?" || last == "…"
    }

    private static func endsWithClausePunctuation(_ word: String) -> Bool {
        let last = lastSignificantCharacter(in: word)
        return last == "," || last == ";" || last == ":" || last == "—" || last == "–"
    }

    private static func lastSignificantCharacter(in word: String) -> Character? {
        let closing: Set<Character> = ["\"", "'", "”", "’", ")", "]", "}"]
        for character in word.reversed() {
            if closing.contains(character) { continue }
            return character
        }
        return nil
    }
}
