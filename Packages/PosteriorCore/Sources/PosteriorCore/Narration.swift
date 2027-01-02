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

// MARK: - Chapters, chunks, and listening time

/// A real heading found in the article body. `paragraphIndex` counts the body
/// plain-text paragraphs (the blocks joined by blank lines), not the title or
/// byline that the narration script prepends.
public struct NarrationHeading: Sendable, Equatable {
    public let title: String
    public let level: Int
    public let paragraphIndex: Int

    public init(title: String, level: Int, paragraphIndex: Int) {
        self.title = title
        self.level = level
        self.paragraphIndex = paragraphIndex
    }
}

/// One bounded render unit. The controller synthesizes chunks one at a time and
/// starts playback as soon as the chunk under the play head is ready, so a long
/// article never has to render in full before the first word is heard.
public struct NarrationChunk: Identifiable, Sendable, Equatable {
    public let id: Int
    public let text: String
    public let sentenceIDs: [Int]
    public let wordCount: Int
    /// The chapter this chunk belongs to, or nil for the title/byline lead and
    /// for every chunk of an article that has no real headings.
    public let chapterIndex: Int?

    public init(
        id: Int,
        text: String,
        sentenceIDs: [Int],
        wordCount: Int,
        chapterIndex: Int?
    ) {
        self.id = id
        self.text = text
        self.sentenceIDs = sentenceIDs
        self.wordCount = wordCount
        self.chapterIndex = chapterIndex
    }
}

/// A heading chapter. Only real `h1`–`h6` elements from the article body become
/// chapters, so an article with no headings exposes no chapter UI at all.
public struct NarrationChapter: Identifiable, Sendable, Equatable {
    public let id: Int
    public let title: String
    public let level: Int
    /// Paragraph index in the full narration script where this heading is spoken.
    public let headingParagraphIndex: Int
    /// The render chunks that make up this chapter. Jumping to the chapter
    /// starts at `chunkRange.lowerBound`.
    public let chunkRange: Range<Int>
    public let wordCount: Int

    public init(
        id: Int,
        title: String,
        level: Int,
        headingParagraphIndex: Int,
        chunkRange: Range<Int>,
        wordCount: Int
    ) {
        self.id = id
        self.title = title
        self.level = level
        self.headingParagraphIndex = headingParagraphIndex
        self.chunkRange = chunkRange
        self.wordCount = wordCount
    }
}

public struct NarrationPlan: Sendable, Equatable {
    public let script: NarrationScript
    public let chunks: [NarrationChunk]
    public let chapters: [NarrationChapter]

    public init(script: NarrationScript, chunks: [NarrationChunk], chapters: [NarrationChapter]) {
        self.script = script
        self.chunks = chunks
        self.chapters = chapters
    }
}

/// Builds the spoken script, extracts real headings from the article body, and
/// cuts the script into bounded chunks. When headings exist, each heading starts
/// a chapter and is also a chunk boundary; the content before the first heading
/// stays a lead that still renders procedurally but does not invent a chapter.
public enum NarrationPlanner {
    /// Target chunk size for articles without headings and for sections long
    /// enough to need several render units.
    public static let minimumChunkWords = 150
    public static let maximumChunkWords = 250

    public static func plan(
        title: String,
        author: String,
        bodyHTML: String,
        plainText: String
    ) -> NarrationPlan {
        var preambleParts = [title]
        if !author.isEmpty {
            preambleParts.append("By \(author)")
        }
        let preambleText = preambleParts.joined(separator: "\n\n")
        let preambleParagraphCount = NarrationScript.segment(preambleText).paragraphs.count

        var parts = preambleParts
        if !plainText.isEmpty {
            parts.append(plainText)
        }
        let script = NarrationScript.segment(parts.joined(separator: "\n\n"))
        guard !script.paragraphs.isEmpty else {
            return NarrationPlan(script: script, chunks: [], chapters: [])
        }

        let bodyParagraphs = NarrationScript.segment(plainText).paragraphs.map(\.text)
        let extracted = NarrationChapterExtractor.headings(in: bodyHTML)
        var headings: [ResolvedHeading] = []
        var searchStart = 0
        for heading in extracted {
            let bodyIndex: Int?
            if heading.paragraphIndex >= searchStart,
               bodyParagraphs.indices.contains(heading.paragraphIndex),
               bodyParagraphs[heading.paragraphIndex] == heading.title {
                bodyIndex = heading.paragraphIndex
            } else if searchStart < bodyParagraphs.count {
                bodyIndex = (searchStart..<bodyParagraphs.count).first {
                    bodyParagraphs[$0] == heading.title
                }
            } else {
                bodyIndex = nil
            }
            guard let bodyIndex else { continue }
            let scriptIndex = preambleParagraphCount + bodyIndex
            guard script.paragraphs.indices.contains(scriptIndex),
                  script.paragraphs[scriptIndex].text == heading.title else {
                continue
            }
            if let last = headings.last, scriptIndex <= last.paragraphIndex {
                continue
            }
            headings.append(ResolvedHeading(
                title: heading.title,
                level: heading.level,
                paragraphIndex: scriptIndex
            ))
            searchStart = bodyIndex + 1
        }

        let sections = makeSections(paragraphCount: script.paragraphs.count, headings: headings)
        var chunks: [NarrationChunk] = []
        var chapters: [NarrationChapter] = []

        for section in sections {
            let startChunk = chunks.count
            appendChunks(for: section, script: script, into: &chunks)
            guard let chapterIndex = section.chapterIndex, let heading = section.heading else {
                continue
            }
            let chunkRange = startChunk..<chunks.count
            let wordCount = chunkRange.reduce(0) { $0 + chunks[$1].wordCount }
            chapters.append(NarrationChapter(
                id: chapterIndex,
                title: heading.title,
                level: heading.level,
                headingParagraphIndex: heading.paragraphIndex,
                chunkRange: chunkRange,
                wordCount: wordCount
            ))
        }

        return NarrationPlan(script: script, chunks: chunks, chapters: chapters)
    }

    private struct ResolvedHeading {
        let title: String
        let level: Int
        let paragraphIndex: Int
    }

    private struct Section {
        let paragraphRange: Range<Int>
        let chapterIndex: Int?
        let heading: ResolvedHeading?
    }

    private static func makeSections(
        paragraphCount: Int,
        headings: [ResolvedHeading]
    ) -> [Section] {
        guard paragraphCount > 0 else { return [] }
        guard !headings.isEmpty else {
            return [Section(paragraphRange: 0..<paragraphCount, chapterIndex: nil, heading: nil)]
        }

        var sections: [Section] = []
        let firstHeading = headings[0].paragraphIndex
        if firstHeading > 0 {
            sections.append(Section(
                paragraphRange: 0..<firstHeading,
                chapterIndex: nil,
                heading: nil
            ))
        }
        for (offset, heading) in headings.enumerated() {
            let next = offset + 1 < headings.count
                ? headings[offset + 1].paragraphIndex
                : paragraphCount
            let end = min(max(next, heading.paragraphIndex), paragraphCount)
            guard heading.paragraphIndex < end else { continue }
            sections.append(Section(
                paragraphRange: heading.paragraphIndex..<end,
                chapterIndex: offset,
                heading: heading
            ))
        }
        return sections
    }

    private static func appendChunks(
        for section: Section,
        script: NarrationScript,
        into chunks: inout [NarrationChunk]
    ) {
        let sentences = section.paragraphRange.flatMap { script.paragraphs[$0].sentences }
        guard !sentences.isEmpty else { return }

        var current: [NarrationSentence] = []
        var currentWords = 0

        func flush() {
            guard !current.isEmpty else { return }
            let text = chunkText(for: current)
            chunks.append(NarrationChunk(
                id: chunks.count,
                text: text,
                sentenceIDs: current.map(\.id),
                wordCount: wordCount(of: text),
                chapterIndex: section.chapterIndex
            ))
            current.removeAll(keepingCapacity: true)
            currentWords = 0
        }

        for (offset, sentence) in sentences.enumerated() {
            let words = wordCount(of: sentence.text)
            // Never let a chunk grow past the bound. The minimum is a target,
            // not a hard floor: a short chapter still becomes one speakable
            // chunk instead of being merged into the next chapter.
            if !current.isEmpty, currentWords + words > maximumChunkWords {
                flush()
            }
            current.append(sentence)
            currentWords += words

            let nextParagraph = offset + 1 < sentences.count
                ? sentences[offset + 1].paragraphIndex
                : nil
            if nextParagraph != sentence.paragraphIndex,
               currentWords >= minimumChunkWords {
                flush()
            }
        }
        flush()
    }

    private static func chunkText(for sentences: [NarrationSentence]) -> String {
        var result = ""
        for (offset, sentence) in sentences.enumerated() {
            if offset > 0 {
                let previous = sentences[offset - 1]
                result += previous.paragraphIndex == sentence.paragraphIndex ? " " : "\n\n"
            }
            result += sentence.text
        }
        return result
    }

    private static func wordCount(of text: String) -> Int {
        text.split(whereSeparator: \.isWhitespace).count
    }
}

/// Listening-time estimates. Reading time is proportional to word count, so the
/// total is taken from the site's reading time when it exists and from the
/// local word count otherwise; either way it is scaled by the listening rate the
/// user can actually follow (~75 wpm) and by the selected speech speed.
public enum NarrationEstimate {
    public static let listeningWordsPerMinute: Double = 75
    /// The reading speed `LWPost.readTimeMinutesValue` falls back to when the
    /// site does not supply a reading time. Reading time is proportional to
    /// words at this rate.
    public static let readingWordsPerMinute: Double = 238

    /// Total listening time before any chunk has rendered. A present
    /// `readTimeMinutes` is converted at the reading/listening ratio; otherwise
    /// the local word count gives the estimate. `speed` is the user's speech
    /// speed multiplier, so 2× halves the prediction.
    public static func totalDuration(
        wordCount: Int,
        readTimeMinutes: Int?,
        speed: Double
    ) -> TimeInterval {
        let safeSpeed = max(speed, 0.01)
        let words: Double
        if let minutes = readTimeMinutes, minutes > 0 {
            words = Double(minutes) * readingWordsPerMinute
        } else {
            words = Double(max(0, wordCount))
        }
        return words / listeningWordsPerMinute * 60 / safeSpeed
    }

    /// Per-chunk estimates allocated in proportion to each chunk's word count.
    /// The estimates sum to `totalDuration`.
    public static func chunkDurations(
        plan: NarrationPlan,
        readTimeMinutes: Int?,
        speed: Double
    ) -> [TimeInterval] {
        let total = totalDuration(
            wordCount: plan.script.wordCount,
            readTimeMinutes: readTimeMinutes,
            speed: speed
        )
        let totalWords = plan.chunks.reduce(0) { $0 + $1.wordCount }
        guard totalWords > 0 else {
            return Array(repeating: 0, count: plan.chunks.count)
        }
        return plan.chunks.map { chunk in
            total * Double(chunk.wordCount) / Double(totalWords)
        }
    }

    /// Chapter estimates, each the sum of its chunks' current durations.
    public static func chapterDurations(
        plan: NarrationPlan,
        readTimeMinutes: Int?,
        speed: Double
    ) -> [TimeInterval] {
        let durations = chunkDurations(
            plan: plan,
            readTimeMinutes: readTimeMinutes,
            speed: speed
        )
        return plan.chapters.map { chapter in
            chapter.chunkRange.reduce(0) { total, index in
                durations.indices.contains(index) ? total + durations[index] : total
            }
        }
    }
}

/// Extracts real headings from sanitized article HTML. The scan mirrors the
/// reader's own block rules (only top-level content blocks become paragraphs),
/// so the resulting paragraph indices line up with
/// `ReaderDocument.plainText`; the planner re-checks each heading against the
/// plain text before it is allowed to become a chapter. A heading tag with no
/// text, a heading nested inside another content block, or an article with no
/// heading tags yields nothing rather than a made-up chapter.
public enum NarrationChapterExtractor {
    public static func headings(in bodyHTML: String) -> [NarrationHeading] {
        guard !bodyHTML.isEmpty else { return [] }
        let blocks = topLevelBlocks(in: bodyHTML)
        var headings: [NarrationHeading] = []
        var paragraphIndex = 0
        for block in blocks {
            defer { paragraphIndex += 1 }
            guard let level = headingLevel(for: block.tag), !block.text.isEmpty else {
                continue
            }
            headings.append(NarrationHeading(
                title: block.text,
                level: level,
                paragraphIndex: paragraphIndex
            ))
        }
        return headings
    }

    private struct Block {
        let tag: String
        let text: String
    }

    private static let blockTags: Set<String> = [
        "p", "h1", "h2", "h3", "h4", "h5", "h6", "li", "blockquote", "pre",
        "figcaption", "dt", "dd", "td", "th", "summary",
    ]
    private static let voidTags: Set<String> = [
        "area", "base", "br", "col", "embed", "hr", "img", "input", "link",
        "meta", "param", "source", "track", "wbr",
    ]

    private static func headingLevel(for tag: String) -> Int? {
        switch tag {
        case "h1": return 1
        case "h2": return 2
        case "h3": return 3
        case "h4": return 4
        case "h5": return 5
        case "h6": return 6
        default: return nil
        }
    }

    private static func topLevelBlocks(in html: String) -> [Block] {
        let characters = Array(html)
        var blocks: [Block] = []
        var stack: [String] = []
        var activeTag = ""
        var rawText = ""

        func appendSpace() {
            guard !rawText.isEmpty, rawText.last?.isWhitespace == false else { return }
            rawText.append(" ")
        }

        func finishBlock() {
            let text = normalizedText(rawText)
            if !text.isEmpty, !activeTag.isEmpty {
                blocks.append(Block(tag: activeTag, text: text))
            }
            rawText = ""
            activeTag = ""
            stack.removeAll(keepingCapacity: true)
        }

        var index = 0
        while index < characters.count {
            let character = characters[index]

            if character != "<" {
                if !activeTag.isEmpty {
                    rawText.append(character)
                }
                index += 1
                continue
            }

            if starts(with: "<!--", in: characters, at: index) {
                var cursor = index + 4
                while cursor + 2 < characters.count {
                    if characters[cursor] == "-",
                       characters[cursor + 1] == "-",
                       characters[cursor + 2] == ">" {
                        break
                    }
                    cursor += 1
                }
                index = cursor + 2 < characters.count ? cursor + 3 : characters.count
                continue
            }

            var cursor = index + 1
            guard cursor < characters.count else { break }
            var isClosing = false
            if characters[cursor] == "/" {
                isClosing = true
                cursor += 1
            }
            while cursor < characters.count, characters[cursor].isWhitespace {
                cursor += 1
            }
            let nameStart = cursor
            while cursor < characters.count, isTagNameCharacter(characters[cursor]) {
                cursor += 1
            }
            guard nameStart < cursor else {
                if !activeTag.isEmpty {
                    rawText.append(character)
                }
                index += 1
                continue
            }
            let name = String(characters[nameStart..<cursor]).lowercased()
            let nameEnd = cursor

            var tagEnd = cursor
            var quote: Character?
            while tagEnd < characters.count {
                let candidate = characters[tagEnd]
                if let openQuote = quote {
                    if candidate == openQuote { quote = nil }
                } else if candidate == "\"" || candidate == "'" {
                    quote = candidate
                } else if candidate == ">" {
                    break
                }
                tagEnd += 1
            }
            guard tagEnd < characters.count else { break }

            var selfClosing = false
            var back = tagEnd - 1
            while back > nameEnd, characters[back].isWhitespace {
                back -= 1
            }
            if back >= nameEnd, characters[back] == "/" {
                selfClosing = true
            }
            index = tagEnd + 1

            if isClosing {
                if !stack.isEmpty, stack.last == name {
                    stack.removeLast()
                    if !stack.isEmpty {
                        appendSpace()
                    }
                } else if let position = stack.lastIndex(of: name) {
                    // Malformed nesting must not swallow the rest of the article.
                    stack.removeSubrange(position...)
                    if !stack.isEmpty {
                        appendSpace()
                    }
                }
                if !stack.isEmpty || activeTag.isEmpty {
                    continue
                }
                finishBlock()
                continue
            }

            if activeTag.isEmpty {
                guard blockTags.contains(name), !selfClosing else { continue }
                activeTag = name
                stack = [name]
                rawText = ""
                continue
            }

            if blockTags.contains(name), !selfClosing {
                appendSpace()
                stack.append(name)
            } else if name == "br" || name == "hr" {
                appendSpace()
            } else if voidTags.contains(name) {
                // Images and other void elements do not contribute text.
                continue
            }
        }

        if !activeTag.isEmpty {
            finishBlock()
        }
        return blocks
    }

    private static func starts(
        with prefix: String,
        in characters: [Character],
        at index: Int
    ) -> Bool {
        let prefixCharacters = Array(prefix)
        guard index + prefixCharacters.count <= characters.count else { return false }
        for offset in 0..<prefixCharacters.count where characters[index + offset] != prefixCharacters[offset] {
            return false
        }
        return true
    }

    private static func isTagNameCharacter(_ character: Character) -> Bool {
        character.isLetter || character.isNumber || character == "-" || character == ":" || character == "_"
    }

    private static let namedEntities: [String: String] = [
        "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'",
        "nbsp": "\u{00A0}", "ndash": "\u{2013}", "mdash": "\u{2014}",
        "hellip": "\u{2026}", "lsquo": "\u{2018}", "rsquo": "\u{2019}",
        "ldquo": "\u{201C}", "rdquo": "\u{201D}", "middot": "\u{00B7}",
        "bull": "\u{2022}", "copy": "\u{00A9}", "reg": "\u{00AE}",
        "trade": "\u{2122}", "times": "\u{00D7}", "divide": "\u{00F7}",
        "deg": "\u{00B0}", "laquo": "\u{00AB}", "raquo": "\u{00BB}",
        "para": "\u{00B6}", "sect": "\u{00A7}", "euro": "\u{20AC}",
        "pound": "\u{00A3}", "yen": "\u{00A5}", "cent": "\u{00A2}",
        "shy": "\u{00AD}", "zwnj": "\u{200C}", "zwj": "\u{200D}",
    ]

    private static func normalizedText(_ raw: String) -> String {
        decodeEntities(raw)
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }

    private static func decodeEntities(_ text: String) -> String {
        guard text.contains("&") else { return text }
        let scalars = Array(text.unicodeScalars)
        var result = String.UnicodeScalarView()
        var index = 0
        while index < scalars.count {
            guard scalars[index] == "&" else {
                result.append(scalars[index])
                index += 1
                continue
            }
            var cursor = index + 1
            var end = -1
            while cursor < scalars.count, cursor - index <= 32 {
                if scalars[cursor] == ";" {
                    end = cursor
                    break
                }
                if scalars[cursor] == "&" || scalars[cursor] == "<" {
                    break
                }
                cursor += 1
            }
            guard end > index + 1 else {
                result.append(scalars[index])
                index += 1
                continue
            }
            let name = String(String.UnicodeScalarView(scalars[(index + 1)..<end]))
            var replacement: String?
            if name.hasPrefix("#") {
                let digits = name.dropFirst()
                let value: UInt32?
                if digits.first == "x" || digits.first == "X" {
                    value = UInt32(digits.dropFirst(), radix: 16)
                } else {
                    value = UInt32(digits, radix: 10)
                }
                if let value, let scalar = Unicode.Scalar(value) {
                    replacement = String(scalar)
                }
            } else if let named = namedEntities[name] {
                replacement = named
            }
            if let replacement {
                result.append(contentsOf: replacement.unicodeScalars)
                index = end + 1
            } else {
                result.append(scalars[index])
                index += 1
            }
        }
        return String(result)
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
