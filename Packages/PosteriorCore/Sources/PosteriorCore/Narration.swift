import Foundation

public struct NarrationSentence: Identifiable, Sendable, Equatable {
    public let id: Int
    public let text: String
    public let paragraphIndex: Int
    /// UTF-16 range in the paragraph's text. WebKit and NSRange both count
    /// UTF-16, so this survives emoji and non-BMP characters.
    public let rangeInParagraph: NSRange

    public init(id: Int, text: String, paragraphIndex: Int, rangeInParagraph: NSRange) {
        self.id = id
        self.text = text
        self.paragraphIndex = paragraphIndex
        self.rangeInParagraph = rangeInParagraph
    }
}

public struct NarrationParagraph: Identifiable, Sendable, Equatable {
    public let id: Int
    public let text: String
    public let sentences: [NarrationSentence]

    public init(id: Int, text: String, sentences: [NarrationSentence]) {
        self.id = id
        self.text = text
        self.sentences = sentences
    }
}

public struct NarrationScript: Sendable, Equatable {
    public let paragraphs: [NarrationParagraph]

    public init(paragraphs: [NarrationParagraph]) {
        self.paragraphs = paragraphs
    }

    public var sentences: [NarrationSentence] {
        paragraphs.flatMap(\.sentences)
    }

    public var plainText: String {
        paragraphs.map(\.text).joined(separator: "\n\n")
    }

    public var wordCount: Int {
        paragraphs.reduce(0) { $0 + $1.text.split(whereSeparator: \.isWhitespace).count }
    }

    /// Segments extracted article text into paragraphs and sentences. TTS is
    /// driven one sentence at a time, with delegate ranges within that sentence.
    /// This is the single place sentence boundaries are decided, so Follow,
    /// Focus, and Captions cannot drift from one another.
    public static func segment(_ text: String) -> NarrationScript {
        let normalized = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let rawParagraphs = normalized.components(separatedBy: "\n\n")
        var paragraphs: [NarrationParagraph] = []
        var nextSentenceID = 0

        for raw in rawParagraphs {
            let paragraph = raw
                .split(whereSeparator: \.isWhitespace)
                .joined(separator: " ")
            guard !paragraph.isEmpty else { continue }

            let paragraphIndex = paragraphs.count
            let ranges = SentenceSplitter.sentenceRanges(in: paragraph)
            var sentences: [NarrationSentence] = []
            for range in ranges {
                let trimmed = String(paragraph[range]).trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { continue }
                let nsRange = NSRange(range, in: paragraph)
                let leading = paragraph[range].prefix { $0.isWhitespace }
                sentences.append(NarrationSentence(
                    id: nextSentenceID,
                    text: trimmed,
                    paragraphIndex: paragraphIndex,
                    rangeInParagraph: NSRange(
                        location: nsRange.location + leading.utf16.count,
                        length: trimmed.utf16.count
                    )
                ))
                nextSentenceID += 1
            }

            // A malformed or unusual paragraph must still be speakable. Dropping
            // it would silently truncate an article.
            if sentences.isEmpty {
                sentences.append(NarrationSentence(
                    id: nextSentenceID,
                    text: paragraph,
                    paragraphIndex: paragraphIndex,
                    rangeInParagraph: NSRange(location: 0, length: paragraph.utf16.count)
                ))
                nextSentenceID += 1
            }

            paragraphs.append(NarrationParagraph(
                id: paragraphIndex,
                text: paragraph,
                sentences: sentences
            ))
        }

        return NarrationScript(paragraphs: paragraphs)
    }

    public func paragraph(forSentenceID id: Int) -> NarrationParagraph? {
        paragraphs.first { paragraph in
            paragraph.sentences.contains { $0.id == id }
        }
    }

    public func sentence(withID id: Int) -> NarrationSentence? {
        for paragraph in paragraphs {
            if let sentence = paragraph.sentences.first(where: { $0.id == id }) {
                return sentence
            }
        }
        return nil
    }

    public func previousSentence(before id: Int) -> NarrationSentence? {
        let all = sentences
        guard let index = all.firstIndex(where: { $0.id == id }), index > 0 else { return nil }
        return all[index - 1]
    }

    public func nextSentence(after id: Int) -> NarrationSentence? {
        let all = sentences
        guard let index = all.firstIndex(where: { $0.id == id }), index + 1 < all.count else { return nil }
        return all[index + 1]
    }

    public var totalSentenceCount: Int {
        paragraphs.reduce(0) { $0 + $1.sentences.count }
    }
}

/// Foundation's `.bySentences` is unavailable in swift-corelibs-foundation, and
/// the app must test identically on Windows and iOS. This scanner splits on
/// sentence terminators while keeping common abbreviations, initials, and
/// decimals intact. It deliberately prefers a missed break over a false one:
/// a missed break is still spoken correctly, while a false break changes rhythm.
enum SentenceSplitter {
    private static let terminators: Set<Character> = [
        ".", "!", "?", "…", "。", "！", "？", "؟", "۔", "।",
    ]
    private static let closers: Set<Character> = [
        "\"", "'", "”", "’", ")", "]", "}", "»", "›",
    ]
    private static let abbreviations: Set<String> = [
        "mr", "mrs", "ms", "dr", "prof", "sr", "jr", "st", "vs", "etc",
        "cf", "fig", "no", "vol", "pp", "ed", "eds", "inc", "ltd", "co",
        "corp", "approx", "dept", "est", "min", "max",
    ]

    static func sentenceRanges(in text: String) -> [Range<String.Index>] {
        let characters = Array(text)
        guard !characters.isEmpty else { return [] }

        var characterRanges: [Range<Int>] = []
        var sentenceStart = 0
        var i = 0

        while i < characters.count {
            guard terminators.contains(characters[i]) else {
                i += 1
                continue
            }

            // A run such as "?!", "..." or a terminator followed by a closing
            // quote belongs to the same boundary.
            var boundary = i + 1
            while boundary < characters.count {
                let next = characters[boundary]
                if terminators.contains(next) || closers.contains(next) {
                    boundary += 1
                } else {
                    break
                }
            }

            if shouldBreak(
                characters: characters,
                terminatorIndex: i,
                nextIndex: boundary
            ) {
                characterRanges.append(sentenceStart..<boundary)
                sentenceStart = boundary
            }
            i = boundary
        }

        if sentenceStart < characters.count {
            characterRanges.append(sentenceStart..<characters.count)
        }
        return characterRanges.map { textRange(for: $0, in: text) }
    }

    private static func shouldBreak(
        characters: [Character],
        terminatorIndex: Int,
        nextIndex: Int
    ) -> Bool {
        let terminator = characters[terminatorIndex]
        let nextIndex = nextNonWhitespaceIndex(from: nextIndex, in: characters)

        guard nextIndex < characters.count else { return true }
        let next = characters[nextIndex]

        // Do not split decimal numbers such as 3.14.
        if terminator == ".", terminatorIndex > 0,
           characters[terminatorIndex - 1].isNumber, next.isNumber {
            return false
        }

        // A question or exclamation mark is almost always a real boundary, even
        // before a lowercase quotation fragment.
        if terminator != "." && terminator != "。" {
            return true
        }

        let previousWord = wordBefore(index: terminatorIndex, in: characters)
        if abbreviations.contains(previousWord.lowercased()) {
            return false
        }

        // Initials (J. R. R.) and acronyms (U.S.) should not start a sentence.
        if previousWord.count == 1 && previousWord.first?.isLetter == true {
            return false
        }

        let prefix = String(characters[max(0, terminatorIndex - 4)..<terminatorIndex]).lowercased()
        if prefix.hasSuffix("e.g") || prefix.hasSuffix("i.e") {
            return false
        }

        // Lowercase continuation is usually an abbreviation or an initialism.
        if next.isLowercase {
            return false
        }

        return true
    }

    private static func nextNonWhitespaceIndex(from index: Int, in characters: [Character]) -> Int {
        var cursor = index
        while cursor < characters.count, characters[cursor].isWhitespace {
            cursor += 1
        }
        return cursor
    }

    private static func wordBefore(index: Int, in characters: [Character]) -> String {
        var cursor = index
        while cursor > 0 {
            let character = characters[cursor - 1]
            if character.isLetter || character.isNumber || character == "'" || character == "’" {
                cursor -= 1
            } else {
                break
            }
        }
        return String(characters[cursor..<index])
    }

    private static func textRange(for offsets: Range<Int>, in text: String) -> Range<String.Index> {
        let start = text.index(text.startIndex, offsetBy: offsets.lowerBound)
        let end = text.index(start, offsetBy: offsets.count)
        return start..<end
    }
}
