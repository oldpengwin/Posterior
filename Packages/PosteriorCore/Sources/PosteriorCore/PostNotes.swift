import Foundation

/// One saved text entry attached to a place in a post. The anchor is the stable
/// identity of the reading position; `createdAt` and the anchor never change
/// when the text is amended, so a note can be re-rendered on the post later.
public struct PostNoteAnchor: Codable, Hashable, Sendable {
    public var blockIndex: Int
    public var characterOffset: Int
    public var snippet: String
    public var scrollFraction: Double

    public init(
        blockIndex: Int,
        characterOffset: Int,
        snippet: String,
        scrollFraction: Double
    ) {
        self.blockIndex = max(0, blockIndex)
        self.characterOffset = max(0, characterOffset)
        self.snippet = String(snippet.prefix(600))
        self.scrollFraction = Self.clampedFraction(scrollFraction)
    }

    private static func clampedFraction(_ value: Double) -> Double {
        guard value.isFinite else { return 0 }
        return min(max(value, 0), 1)
    }

    private enum CodingKeys: String, CodingKey {
        case blockIndex
        case characterOffset
        case snippet
        case scrollFraction
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            blockIndex: try container.decode(Int.self, forKey: .blockIndex),
            characterOffset: try container.decode(Int.self, forKey: .characterOffset),
            snippet: try container.decode(String.self, forKey: .snippet),
            scrollFraction: try container.decode(Double.self, forKey: .scrollFraction)
        )
    }
}

public struct PostNoteEntry: Codable, Hashable, Identifiable, Sendable {
    public let id: UUID
    public var text: String
    public let createdAt: Date
    public var updatedAt: Date
    public let anchor: PostNoteAnchor

    public init(
        id: UUID = UUID(),
        text: String,
        createdAt: Date,
        updatedAt: Date,
        anchor: PostNoteAnchor
    ) {
        self.id = id
        self.text = text
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.anchor = anchor
    }

    /// Position first, creation time second. Two entries at the same position
    /// are both kept; the newer one sits after the older one. The UUID only
    /// breaks an exact timestamp tie so sorting is deterministic.
    public static func isOrderedBefore(_ lhs: PostNoteEntry, _ rhs: PostNoteEntry) -> Bool {
        if lhs.anchor.blockIndex != rhs.anchor.blockIndex {
            return lhs.anchor.blockIndex < rhs.anchor.blockIndex
        }
        if lhs.anchor.characterOffset != rhs.anchor.characterOffset {
            return lhs.anchor.characterOffset < rhs.anchor.characterOffset
        }
        if lhs.createdAt != rhs.createdAt {
            return lhs.createdAt < rhs.createdAt
        }
        return lhs.id.uuidString < rhs.id.uuidString
    }
}

public struct PostNote: Codable, Hashable, Identifiable, Sendable {
    public let postID: String
    public var title: String
    public var sourceURL: String?
    public var forumName: String
    public let createdAt: Date
    public var updatedAt: Date
    public var entries: [PostNoteEntry]

    public var id: String { postID }

    public var displayTitle: String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Untitled post" : trimmed
    }

    public var orderedEntries: [PostNoteEntry] {
        entries.sorted(by: PostNoteEntry.isOrderedBefore)
    }

    public init(
        postID: String,
        title: String,
        sourceURL: String?,
        forumName: String,
        createdAt: Date,
        updatedAt: Date,
        entries: [PostNoteEntry] = []
    ) {
        self.postID = postID
        self.title = title
        self.sourceURL = sourceURL
        self.forumName = forumName
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.entries = entries.sorted(by: PostNoteEntry.isOrderedBefore)
    }

    public func entry(withID id: UUID) -> PostNoteEntry? {
        entries.first { $0.id == id }
    }

    public mutating func sortEntries() {
        entries.sort(by: PostNoteEntry.isOrderedBefore)
    }

    /// Appends a new entry and returns it. Existing entries are never replaced,
    /// even when the new one lands on the same anchor and second.
    @discardableResult
    public mutating func addEntry(
        anchor: PostNoteAnchor,
        text: String = "",
        at date: Date
    ) -> PostNoteEntry {
        let entry = PostNoteEntry(
            text: text,
            createdAt: date,
            updatedAt: date,
            anchor: anchor
        )
        entries.append(entry)
        entries.sort(by: PostNoteEntry.isOrderedBefore)
        updatedAt = date
        return entry
    }

    /// Amends the text only. The entry's creation time and anchor are preserved.
    @discardableResult
    public mutating func updateEntryText(
        id: UUID,
        text: String,
        at date: Date
    ) -> Bool {
        guard let index = entries.firstIndex(where: { $0.id == id }) else { return false }
        guard entries[index].text != text else { return false }
        entries[index].text = text
        entries[index].updatedAt = date
        updatedAt = date
        return true
    }

    /// Removes exactly one entry and leaves every other entry untouched. The
    /// note stays valid when the last entry goes; the NotesStore decides whether
    /// an empty note should remain on disk.
    @discardableResult
    public mutating func removeEntry(id: UUID, at date: Date) -> Bool {
        guard let index = entries.firstIndex(where: { $0.id == id }) else { return false }
        entries.remove(at: index)
        updatedAt = date
        return true
    }

    /// Adds a raw transcript to one entry. The transcript itself is never
    /// trimmed, rewritten, or punctuation-normalised; only a separating newline
    /// is inserted when the entry already has text.
    @discardableResult
    public mutating func appendTranscript(
        _ transcript: String,
        to id: UUID,
        at date: Date
    ) -> Bool {
        guard !transcript.isEmpty,
              let index = entries.firstIndex(where: { $0.id == id }) else { return false }
        var entry = entries[index]
        if entry.text.isEmpty {
            entry.text = transcript
        } else {
            let separator = entry.text.hasSuffix("\n") ? "\n" : "\n\n"
            entry.text += separator + transcript
        }
        entry.updatedAt = date
        entries[index] = entry
        updatedAt = date
        return true
    }

    private enum CodingKeys: String, CodingKey {
        case postID
        case title
        case sourceURL
        case forumName
        case createdAt
        case updatedAt
        case entries
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let postID = try container.decode(String.self, forKey: .postID)
        guard !postID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw DecodingError.dataCorruptedError(
                forKey: .postID,
                in: container,
                debugDescription: "A note must have a post identifier."
            )
        }
        let entries = try container.decode([PostNoteEntry].self, forKey: .entries)
        self.init(
            postID: postID,
            title: try container.decode(String.self, forKey: .title),
            sourceURL: try container.decodeIfPresent(String.self, forKey: .sourceURL),
            forumName: try container.decode(String.self, forKey: .forumName),
            createdAt: try container.decode(Date.self, forKey: .createdAt),
            updatedAt: try container.decode(Date.self, forKey: .updatedAt),
            entries: entries
        )
    }
}

public enum PostNoteMarkdownError: Error, Equatable, Sendable {
    case missingStructuredData
    case invalidStructuredData
    case invalidPostID
}

/// The markdown file is both the readable/exportable artefact and the store
/// format. Structured data lives in a base64 block at the end, so text inside
/// an entry cannot forge a marker and the human-readable body can stay plain.
public enum PostNoteMarkdown {
    private static let marker = "<!-- posterior-note-data:v1"

    public static func encode(_ note: PostNote) throws -> String {
        var canonical = note
        canonical.sortEntries()

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .millisecondsSince1970
        let data = try encoder.encode(canonical)
        let structured = data.base64EncodedString()

        var lines: [String] = []
        lines.append("# Notes: \(inline(canonical.displayTitle))")
        lines.append("")
        lines.append("- **Post ID:** \(inline(canonical.postID))")
        lines.append("- **Forum:** \(inline(canonical.forumName.isEmpty ? "Unknown forum" : canonical.forumName))")
        if let sourceURL = canonical.sourceURL, !sourceURL.isEmpty {
            lines.append("- **URL:** \(inline(sourceURL))")
        } else {
            lines.append("- **URL:** Not recorded")
        }
        lines.append("- **Created:** \(timestamp(canonical.createdAt))")
        lines.append("- **Updated:** \(timestamp(canonical.updatedAt))")
        lines.append("- **Entries:** \(canonical.entries.count)")
        lines.append("")

        let entries = canonical.orderedEntries
        for (index, entry) in entries.enumerated() {
            lines.append("## Entry \(index + 1) — \(timestamp(entry.createdAt))")
            lines.append("")
            lines.append("- **Created:** \(timestamp(entry.createdAt))")
            lines.append("- **Updated:** \(timestamp(entry.updatedAt))")
            lines.append("- **Position:** block \(entry.anchor.blockIndex + 1), character \(entry.anchor.characterOffset), \(percent(entry.anchor.scrollFraction)) through the post")
            lines.append("- **Anchor text:** \(inline(entry.anchor.snippet))")
            lines.append("")
            lines.append(entry.text)
            lines.append("")
            lines.append("---")
            lines.append("")
        }

        lines.append("<!-- The readable notes end here. Posterior reads the structured copy below. -->")
        lines.append(marker)
        lines.append(structured)
        lines.append("-->")
        lines.append("")
        return lines.joined(separator: "\n")
    }

    public static func decode(_ markdown: String) throws -> PostNote {
        // The structured block is appended last. Searching backwards keeps an
        // entry that contains the marker text from shadowing the real block.
        guard let markerRange = markdown.range(of: marker, options: .backwards) else {
            throw PostNoteMarkdownError.missingStructuredData
        }
        let remainder = markdown[markerRange.upperBound...]
        guard let firstNewline = remainder.firstIndex(where: { $0 == "\n" || $0 == "\r" }) else {
            throw PostNoteMarkdownError.missingStructuredData
        }
        var contentStart = remainder.index(after: firstNewline)
        if firstNewline < remainder.endIndex,
           remainder[firstNewline] == "\r",
           contentStart < remainder.endIndex,
           remainder[contentStart] == "\n" {
            contentStart = remainder.index(after: contentStart)
        }
        let afterNewline = remainder[contentStart...]
        guard let endRange = afterNewline.range(of: "-->") else {
            throw PostNoteMarkdownError.missingStructuredData
        }
        let base64Text = afterNewline[..<endRange.lowerBound]
            .filter { !$0.isWhitespace }
        guard let data = Data(base64Encoded: String(base64Text)) else {
            throw PostNoteMarkdownError.invalidStructuredData
        }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .millisecondsSince1970
        do {
            var note = try decoder.decode(PostNote.self, from: data)
            guard !note.postID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw PostNoteMarkdownError.invalidPostID
            }
            guard Set(note.entries.map(\.id)).count == note.entries.count else {
                throw PostNoteMarkdownError.invalidStructuredData
            }
            note.sortEntries()
            return note
        } catch let error as PostNoteMarkdownError {
            throw error
        } catch {
            throw PostNoteMarkdownError.invalidStructuredData
        }
    }

    private static func inline(_ value: String) -> String {
        var result = ""
        var previousWasSpace = true
        for character in value {
            if character.isWhitespace {
                if !previousWasSpace {
                    result.append(" ")
                    previousWasSpace = true
                }
            } else {
                result.append(character)
                previousWasSpace = false
            }
        }
        return result.trimmingCharacters(in: .whitespaces)
    }

    private static func timestamp(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.string(from: date)
    }

    private static func percent(_ fraction: Double) -> String {
        "\(Int((fraction * 100).rounded()))%"
    }
}

/// Filenames are deliberately human-readable but still constrained to a single
/// ordinary file inside the Notes directory. The post ID is the identity and is
/// only added to a filename when two posts would otherwise collide.
public enum PostNoteNaming {
    public static let directoryName = "Notes"
    /// Obsidian refuses a colon in a filename, so new note files use the
    /// `note - <title>.md` form.
    public static let prefix = "note - "
    /// Releases before this one wrote `notes: <title>.md`. Those files are still
    /// loaded and are migrated to the new name on their next save.
    public static let legacyPrefix = "notes: "
    public static let fileExtension = "md"
    private static let maximumTitleBytes = 160

    public static func sanitizedTitle(_ title: String) -> String {
        let normalized = title.precomposedStringWithCanonicalMapping
        var result = ""
        var previousWasSpace = true

        func appendSpace() {
            if !previousWasSpace {
                result.append(" ")
                previousWasSpace = true
            }
        }

        for character in normalized {
            if character.isWhitespace { appendSpace(); continue }
            if character == "/" || character == "\\" || character == ":"
                || character == "?" || character == "*" || character == "|"
                || character == "\"" || character == "<" || character == ">"
                || character == "\u{0}" {
                appendSpace()
                continue
            }
            if character.unicodeScalars.contains(where: {
                $0.properties.generalCategory == .control
            }) {
                appendSpace()
                continue
            }
            // APFS rejects filename scalars that were unassigned in Unicode
            // 9.0, even on current releases. Keep the visible title intact but
            // never let a newer emoji make the file un-creatable.
            if character.unicodeScalars.contains(where: { !isUnicode9Assigned($0) }) {
                appendSpace()
                continue
            }
            result.append(character)
            previousWasSpace = false
        }

        var trimmed = result.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty || trimmed == "." || trimmed == ".." {
            trimmed = "Untitled"
        }

        var limited = ""
        var bytes = 0
        for character in trimmed {
            let count = String(character).utf8.count
            if bytes + count > maximumTitleBytes { break }
            limited.append(character)
            bytes += count
        }
        limited = limited.trimmingCharacters(in: .whitespaces)
        if limited.isEmpty || limited == "." || limited == ".." {
            limited = "Untitled"
        }
        return limited
    }

    private static func isUnicode9Assigned(_ scalar: Unicode.Scalar) -> Bool {
        guard let age = scalar.properties.age else { return false }
        return age.major < 9 || (age.major == 9 && age.minor == 0)
    }

    public static func fileName(title: String) -> String {
        "\(prefix)\(sanitizedTitle(title)).\(fileExtension)"
    }

    public static func fileName(
        title: String,
        postID: String,
        collisionIndex: Int
    ) -> String {
        guard collisionIndex > 0 else { return fileName(title: title) }
        let identifier = sanitizedIdentifier(postID)
        let suffix = collisionIndex == 1 ? identifier : "\(identifier) \(collisionIndex)"
        return "\(prefix)\(sanitizedTitle(title)) [\(suffix)].\(fileExtension)"
    }

    public static func sanitizedIdentifier(_ postID: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        var value = ""
        var bytes = 0
        for scalar in postID.unicodeScalars where allowed.contains(scalar) && isUnicode9Assigned(scalar) {
            let count = String(scalar).utf8.count
            if bytes + count > 40 { break }
            value.unicodeScalars.append(scalar)
            bytes += count
        }
        if value.isEmpty { return "post" }
        return value
    }

    public static func isLegacyFileName(_ name: String) -> Bool {
        name.hasPrefix(legacyPrefix) && name.hasSuffix(".\(fileExtension)")
    }

    public static func isSafeFileName(_ name: String) -> Bool {
        guard !name.isEmpty,
              !name.hasPrefix("."),
              name.hasPrefix(prefix) || name.hasPrefix(legacyPrefix),
              name.hasSuffix(".\(fileExtension)"),
              !name.contains("/"),
              !name.contains("\\"),
              !name.contains("\u{0}"),
              !name.unicodeScalars.contains(where: {
                  $0.properties.generalCategory == .control
              }) else { return false }
        return true
    }
}
