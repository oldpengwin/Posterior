import Foundation
import XCTest
@testable import PosteriorCore

final class PostNotesTests: XCTestCase {
    private func anchor(_ block: Int, _ offset: Int, _ fraction: Double = 0.25) -> PostNoteAnchor {
        PostNoteAnchor(
            blockIndex: block,
            characterOffset: offset,
            snippet: "line \(block), character \(offset)",
            scrollFraction: fraction
        )
    }

    func testAddingAnEntryNeverOverwritesTheEarlierOne() throws {
        let start = Date(timeIntervalSince1970: 1_767_300_000)
        let oldID = UUID()
        let oldAnchor = anchor(2, 10)
        let oldEntry = PostNoteEntry(
            id: oldID,
            text: "The first thought.",
            createdAt: start,
            updatedAt: start,
            anchor: oldAnchor
        )
        var note = PostNote(
            postID: "post-1",
            title: "A post",
            sourceURL: "https://www.lesswrong.com/posts/post-1",
            forumName: "LessWrong",
            createdAt: start,
            updatedAt: start,
            entries: [oldEntry]
        )

        let newEntry = note.addEntry(anchor: oldAnchor, text: "The second thought.", at: start.addingTimeInterval(5))
        XCTAssertEqual(note.entries.count, 2)
        XCTAssertEqual(note.entry(withID: oldID)?.text, "The first thought.")
        XCTAssertEqual(note.entry(withID: newEntry.id)?.text, "The second thought.")
        XCTAssertEqual(note.orderedEntries.first?.id, oldID)
        XCTAssertEqual(note.orderedEntries.last?.id, newEntry.id)

        let decoded = try PostNoteMarkdown.decode(PostNoteMarkdown.encode(note))
        XCTAssertEqual(decoded.entries.count, 2)
        XCTAssertEqual(decoded.entry(withID: oldID)?.text, "The first thought.")
        XCTAssertEqual(decoded.entry(withID: newEntry.id)?.text, "The second thought.")
    }

    func testEntriesSortByAnchorThenCreationTime() {
        let start = Date(timeIntervalSince1970: 1_767_300_000)
        let lastBlock = PostNoteEntry(text: "last", createdAt: start.addingTimeInterval(30), updatedAt: start.addingTimeInterval(30), anchor: anchor(2, 5))
        let firstBlockLater = PostNoteEntry(text: "later", createdAt: start.addingTimeInterval(20), updatedAt: start.addingTimeInterval(20), anchor: anchor(1, 100))
        let firstBlockEarlier = PostNoteEntry(text: "earlier", createdAt: start.addingTimeInterval(10), updatedAt: start.addingTimeInterval(10), anchor: anchor(1, 100))
        let sameAnchorLater = PostNoteEntry(text: "same anchor later", createdAt: start.addingTimeInterval(40), updatedAt: start.addingTimeInterval(40), anchor: anchor(1, 100))
        let earliestOffset = PostNoteEntry(text: "earliest offset", createdAt: start.addingTimeInterval(50), updatedAt: start.addingTimeInterval(50), anchor: anchor(1, 20))

        let note = PostNote(
            postID: "post-2",
            title: "Order",
            sourceURL: nil,
            forumName: "LessWrong",
            createdAt: start,
            updatedAt: start,
            entries: [lastBlock, firstBlockLater, sameAnchorLater, firstBlockEarlier, earliestOffset]
        )

        XCTAssertEqual(
            note.orderedEntries.map(\.text),
            ["earliest offset", "earlier", "later", "same anchor later", "last"]
        )
    }

    func testAddingAnEntryAtAnEarlierAnchorIsSandwichedIntoPosition() {
        let start = Date(timeIntervalSince1970: 1_767_300_000)
        var note = PostNote(
            postID: "post-6",
            title: "Sandwich",
            sourceURL: nil,
            forumName: "LessWrong",
            createdAt: start,
            updatedAt: start
        )
        let late = note.addEntry(anchor: anchor(5, 0), text: "late", at: start.addingTimeInterval(30))
        let early = note.addEntry(anchor: anchor(2, 0), text: "early", at: start.addingTimeInterval(10))
        let middle = note.addEntry(anchor: anchor(4, 0), text: "middle", at: start.addingTimeInterval(20))

        XCTAssertEqual(note.orderedEntries.map(\.id), [early.id, middle.id, late.id])
        XCTAssertEqual(note.entries.count, 3)
    }

    func testEditingTextKeepsTheAnchorAndCreationTimestamp() {
        let start = Date(timeIntervalSince1970: 1_767_300_000)
        let originalAnchor = anchor(4, 12, 0.5)
        var note = PostNote(
            postID: "post-3",
            title: "Edit",
            sourceURL: nil,
            forumName: "LessWrong",
            createdAt: start,
            updatedAt: start
        )
        let entry = note.addEntry(anchor: originalAnchor, text: "Draft", at: start)
        let editedAt = start.addingTimeInterval(60)

        XCTAssertTrue(note.updateEntryText(id: entry.id, text: "Finished", at: editedAt))
        let updated = note.entry(withID: entry.id)
        XCTAssertEqual(updated?.text, "Finished")
        XCTAssertEqual(updated?.createdAt, start)
        XCTAssertEqual(updated?.updatedAt, editedAt)
        XCTAssertEqual(updated?.anchor, originalAnchor)
    }

    func testTranscriptIsAppendedVerbatim() {
        let start = Date(timeIntervalSince1970: 1_767_300_000)
        var note = PostNote(
            postID: "post-4",
            title: "Transcript",
            sourceURL: nil,
            forumName: "LessWrong",
            createdAt: start,
            updatedAt: start
        )
        let entry = note.addEntry(anchor: anchor(0, 0), text: "My typed introduction.", at: start)
        let rawTranscript = "  so the point I was making is\u{2026} exactly this.\n"

        XCTAssertTrue(note.appendTranscript(rawTranscript, to: entry.id, at: start.addingTimeInterval(2)))
        let text = note.entry(withID: entry.id)?.text ?? ""
        XCTAssertTrue(text.hasPrefix("My typed introduction.\n\n"))
        XCTAssertTrue(text.contains(rawTranscript))
        XCTAssertTrue(text.hasSuffix(rawTranscript))
    }

    func testRemovingOneEntryKeepsEveryOtherEntryAndCanLeaveAValidEmptyNote() throws {
        let start = Date(timeIntervalSince1970: 1_767_300_000)
        var note = PostNote(
            postID: "post-remove",
            title: "Remove",
            sourceURL: nil,
            forumName: "LessWrong",
            createdAt: start,
            updatedAt: start
        )
        let first = note.addEntry(anchor: anchor(1, 0), text: "first", at: start)
        let second = note.addEntry(anchor: anchor(3, 0), text: "second", at: start.addingTimeInterval(1))
        let third = note.addEntry(anchor: anchor(5, 0), text: "third", at: start.addingTimeInterval(2))

        XCTAssertTrue(note.removeEntry(id: second.id, at: start.addingTimeInterval(10)))
        XCTAssertEqual(note.entries.map(\.id), [first.id, third.id])
        XCTAssertEqual(note.entry(withID: first.id)?.text, "first")
        XCTAssertEqual(note.entry(withID: third.id)?.text, "third")
        XCTAssertEqual(note.updatedAt, start.addingTimeInterval(10))

        XCTAssertFalse(note.removeEntry(id: second.id, at: start.addingTimeInterval(11)))
        XCTAssertTrue(note.removeEntry(id: first.id, at: start.addingTimeInterval(12)))
        XCTAssertTrue(note.removeEntry(id: third.id, at: start.addingTimeInterval(13)))
        XCTAssertTrue(note.entries.isEmpty)

        let decoded = try PostNoteMarkdown.decode(PostNoteMarkdown.encode(note))
        XCTAssertTrue(decoded.entries.isEmpty)
        XCTAssertEqual(decoded.postID, "post-remove")
    }

    func testMarkdownRoundTripPreservesHostileAndUnicodeText() throws {
        let start = Date(timeIntervalSince1970: 1_767_300_000)
        let markerLikeText = "Before the marker.\n<!-- posterior-note-data:v1\nAAAA\n-->\nمرحبا بالعالم 世界 \u{7}After."
        var note = PostNote(
            postID: "post-5",
            title: "A «title» / with slices",
            sourceURL: "https://www.lesswrong.com/posts/post-5?x=1",
            forumName: "LessWrong",
            createdAt: start,
            updatedAt: start
        )
        let first = note.addEntry(anchor: anchor(1, 7, 0.33), text: markerLikeText, at: start)
        note.addEntry(anchor: anchor(3, 2, 0.8), text: "Second entry.", at: start.addingTimeInterval(1))

        let markdown = try PostNoteMarkdown.encode(note)
        XCTAssertTrue(markdown.contains("# Notes: A «title» / with slices"))
        XCTAssertTrue(markdown.contains("https://www.lesswrong.com/posts/post-5?x=1"))
        XCTAssertTrue(markdown.contains("LessWrong"))
        XCTAssertTrue(markdown.contains("block 2, character 7, 33% through the post"))
        XCTAssertTrue(markdown.contains(markerLikeText))
        XCTAssertTrue(markdown.contains("Second entry."))

        let decoded = try PostNoteMarkdown.decode(markdown)
        XCTAssertEqual(decoded.postID, note.postID)
        XCTAssertEqual(decoded.entries.count, 2)
        XCTAssertEqual(decoded.entry(withID: first.id)?.text, markerLikeText)
        XCTAssertEqual(decoded.entries.map(\.anchor), note.orderedEntries.map(\.anchor))
    }

    func testSubMillisecondCreationOrderSurvivesTheRoundTrip() throws {
        let base = Date(timeIntervalSince1970: 1_767_300_000.123456)
        // The earlier entry gets the lexicographically larger UUID so a
        // timestamp truncated to whole milliseconds would flip the order.
        let earlierID = try XCTUnwrap(UUID(uuidString: "FFFFFFFF-FFFF-FFFF-FFFF-FFFFFFFFFFFF"))
        let laterID = try XCTUnwrap(UUID(uuidString: "00000000-0000-0000-0000-000000000001"))
        let earlier = PostNoteEntry(
            id: earlierID,
            text: "earlier",
            createdAt: base,
            updatedAt: base,
            anchor: anchor(1, 5)
        )
        let later = PostNoteEntry(
            id: laterID,
            text: "later",
            createdAt: base.addingTimeInterval(0.000001),
            updatedAt: base.addingTimeInterval(0.000001),
            anchor: anchor(1, 5)
        )
        let note = PostNote(
            postID: "post-7",
            title: "Precision",
            sourceURL: nil,
            forumName: "LessWrong",
            createdAt: base,
            updatedAt: base,
            entries: [later, earlier]
        )

        let decoded = try PostNoteMarkdown.decode(PostNoteMarkdown.encode(note))
        XCTAssertEqual(decoded.orderedEntries.map(\.id), [earlierID, laterID])
        XCTAssertLessThan(
            abs((decoded.entry(withID: earlierID)?.createdAt ?? .distantPast).timeIntervalSince(base)),
            0.0000001
        )
    }

    func testCorruptMarkdownIsRejected() {
        XCTAssertThrowsError(try PostNoteMarkdown.decode("not a note")) { error in
            XCTAssertEqual(error as? PostNoteMarkdownError, .missingStructuredData)
        }
        XCTAssertThrowsError(try PostNoteMarkdown.decode("<!-- posterior-note-data:v1\nnot base64\n-->")) { error in
            XCTAssertEqual(error as? PostNoteMarkdownError, .invalidStructuredData)
        }
    }

    func testFilenamesAreHumanReadableAndContained() {
        let title = "../../etc/passwd: \"quoted\"\nnext\u{0}"
        let sanitized = PostNoteNaming.sanitizedTitle(title)
        let fileName = PostNoteNaming.fileName(title: title)

        XCTAssertFalse(sanitized.contains("/"))
        XCTAssertFalse(sanitized.contains("\\"))
        XCTAssertFalse(sanitized.contains(":"))
        XCTAssertFalse(sanitized.contains("\n"))
        XCTAssertFalse(sanitized.contains("\u{0}"))
        XCTAssertTrue(fileName.hasPrefix("note - "))
        XCTAssertTrue(fileName.hasSuffix(".md"))
        XCTAssertTrue(PostNoteNaming.isSafeFileName(fileName))
        XCTAssertEqual(PostNoteNaming.sanitizedTitle(".."), "Untitled")
        XCTAssertEqual(PostNoteNaming.sanitizedTitle("   "), "Untitled")
    }

    func testNewFilenamesUseTheNoteDashFormAndLegacyNamesStillLoad() {
        let title = "Why: a note"
        XCTAssertEqual(PostNoteNaming.sanitizedTitle(title), "Why a note")
        XCTAssertEqual(PostNoteNaming.fileName(title: title), "note - Why a note.md")
        XCTAssertFalse(PostNoteNaming.isLegacyFileName("note - Why a note.md"))

        let legacy = "notes: Why a note.md"
        XCTAssertTrue(PostNoteNaming.isSafeFileName(legacy))
        XCTAssertTrue(PostNoteNaming.isLegacyFileName(legacy))
        XCTAssertTrue(PostNoteNaming.isSafeFileName("note - Why a note.md"))

        XCTAssertFalse(PostNoteNaming.isSafeFileName("notes: ../notes.md"))
        XCTAssertFalse(PostNoteNaming.isSafeFileName("Why a note.md"))
        XCTAssertFalse(PostNoteNaming.isSafeFileName("note - Why a note.txt"))
    }

    func testNewerThanAPFSUnicode9ScalarsAreRemovedFromTheFilename() {
        let sanitized = PostNoteNaming.sanitizedTitle("Newer emoji 🫠 stays visible in the note")
        XCTAssertTrue(sanitized.hasPrefix("Newer emoji"))
        XCTAssertFalse(sanitized.contains("🫠"))
        XCTAssertTrue(PostNoteNaming.isSafeFileName(PostNoteNaming.fileName(title: "Newer emoji 🫠")))
    }

    func testUnicodeTitleIsLengthBoundedByUTF8Bytes() {
        let title = String(repeating: "界", count: 400)
        let sanitized = PostNoteNaming.sanitizedTitle(title)
        XCTAssertLessThanOrEqual(sanitized.utf8.count, 160)
        XCTAssertFalse(sanitized.isEmpty)
    }

    func testCollisionNameIsStableAndSafe() {
        let base = PostNoteNaming.fileName(title: "Same title")
        let collided = PostNoteNaming.fileName(
            title: "Same title",
            postID: "../post id/one",
            collisionIndex: 1
        )
        XCTAssertEqual(base, "note - Same title.md")
        XCTAssertNotEqual(base, collided)
        XCTAssertTrue(collided.hasPrefix("note - Same title ["))
        XCTAssertTrue(collided.contains("[postid"))
        XCTAssertFalse(collided.contains("/"))
        XCTAssertTrue(PostNoteNaming.isSafeFileName(collided))
        XCTAssertTrue(PostNoteNaming.isSafeFileName("notes: Same title [postid].md"))
        XCTAssertTrue(PostNoteNaming.isLegacyFileName("notes: Same title [postid].md"))
    }

    func testAnchorRejectsInvalidValues() {
        let anchor = PostNoteAnchor(blockIndex: -4, characterOffset: -2, snippet: "x", scrollFraction: 4)
        XCTAssertEqual(anchor.blockIndex, 0)
        XCTAssertEqual(anchor.characterOffset, 0)
        XCTAssertEqual(anchor.scrollFraction, 1)

        let nanAnchor = PostNoteAnchor(blockIndex: 1, characterOffset: 1, snippet: "x", scrollFraction: .nan)
        XCTAssertEqual(nanAnchor.scrollFraction, 0)
    }
}
