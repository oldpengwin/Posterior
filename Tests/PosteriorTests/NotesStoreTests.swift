import XCTest
import PosteriorCore
@testable import Posterior

@MainActor
final class NotesStoreTests: XCTestCase {
    private func makeStore() -> (store: NotesStore, cleanup: URL, notesRoot: URL) {
        let cleanup = FileManager.default.temporaryDirectory
            .appendingPathComponent("PosteriorNotesTests-\(UUID().uuidString)", isDirectory: true)
        let base = cleanup.appendingPathComponent("Posterior", isDirectory: true)
        let storage = ReaderStorage(rootDirectory: base)
        return (
            NotesStore(storage: storage),
            cleanup,
            base.appendingPathComponent(PostNoteNaming.directoryName, isDirectory: true)
        )
    }

    private func anchor(_ block: Int, _ offset: Int) -> PostNoteAnchor {
        PostNoteAnchor(
            blockIndex: block,
            characterOffset: offset,
            snippet: "snippet \(block):\(offset)",
            scrollFraction: 0.25
        )
    }

    func testOpeningTheSamePostTwiceDoesNotCreateADuplicateNote() async throws {
        let (store, cleanup, notesRoot) = makeStore()
        defer { try? FileManager.default.removeItem(at: cleanup) }

        await store.loadIfNeeded()
        let first = await store.openOrCreateNote(
            postID: "post-1",
            title: "A post",
            sourceURL: "https://www.lesswrong.com/posts/post-1",
            forumName: "LessWrong",
            anchor: anchor(2, 10)
        )
        let second = await store.openOrCreateNote(
            postID: "post-1",
            title: "A post",
            sourceURL: "https://www.lesswrong.com/posts/post-1",
            forumName: "LessWrong",
            anchor: anchor(8, 0)
        )
        XCTAssertEqual(first, second)
        XCTAssertEqual(store.note(for: "post-1")?.entries.count, 1)

        await store.flush()
        XCTAssertNil(store.errorMessage)
        let files = try FileManager.default.contentsOfDirectory(atPath: notesRoot.path)
        XCTAssertEqual(files, ["notes: A post.md"])
    }

    func testNewEntryDoesNotOverwriteTheOldEntryOnDisk() async throws {
        let (store, cleanup, _) = makeStore()
        defer { try? FileManager.default.removeItem(at: cleanup) }

        await store.loadIfNeeded()
        let openedID = await store.openOrCreateNote(
            postID: "post-1",
            title: "A post",
            sourceURL: nil,
            forumName: "LessWrong",
            anchor: anchor(2, 10)
        )
        let entryID = try XCTUnwrap(openedID)
        store.updateEntryText(postID: "post-1", entryID: entryID, text: "The first thought.")
        let addedID = try XCTUnwrap(store.addEntry(postID: "post-1", anchor: anchor(2, 10)))
        store.updateEntryText(postID: "post-1", entryID: addedID, text: "The second thought.")
        await store.flush()

        XCTAssertNil(store.errorMessage)
        let url = try XCTUnwrap(store.fileURL(for: "post-1"))
        let markdown = try String(contentsOf: url, encoding: .utf8)
        let decoded = try PostNoteMarkdown.decode(markdown)
        XCTAssertEqual(decoded.entries.count, 2)
        XCTAssertEqual(decoded.entry(withID: entryID)?.text, "The first thought.")
        XCTAssertEqual(decoded.entry(withID: addedID)?.text, "The second thought.")
        XCTAssertEqual(decoded.entries.first?.id, entryID)
        XCTAssertEqual(decoded.entries.last?.id, addedID)
    }

    func testTranscriptIsStoredRawAndUsesTheSelectedEntry() async throws {
        let (store, cleanup, _) = makeStore()
        defer { try? FileManager.default.removeItem(at: cleanup) }

        await store.loadIfNeeded()
        let openedID = await store.openOrCreateNote(
            postID: "post-1",
            title: "A post",
            sourceURL: nil,
            forumName: "LessWrong",
            anchor: anchor(0, 4)
        )
        let entryID = try XCTUnwrap(openedID)
        store.updateEntryText(postID: "post-1", entryID: entryID, text: "Typed first.")
        let raw = "  raw transcript with no rewrite…\n"
        XCTAssertTrue(store.appendTranscript(postID: "post-1", entryID: entryID, transcript: raw))
        await store.flush()

        let url = try XCTUnwrap(store.fileURL(for: "post-1"))
        let decoded = try PostNoteMarkdown.decode(try String(contentsOf: url, encoding: .utf8))
        let text = try XCTUnwrap(decoded.entry(withID: entryID)?.text)
        XCTAssertTrue(text.hasPrefix("Typed first.\n\n"))
        XCTAssertTrue(text.hasSuffix(raw))
    }

    func testCollidingTitlesStillProduceOneNotePerPost() async throws {
        let (store, cleanup, _) = makeStore()
        defer { try? FileManager.default.removeItem(at: cleanup) }

        await store.loadIfNeeded()
        _ = await store.openOrCreateNote(
            postID: "post-a",
            title: "Same title",
            sourceURL: nil,
            forumName: "LessWrong",
            anchor: anchor(0, 0)
        )
        _ = await store.openOrCreateNote(
            postID: "post-b",
            title: "Same title",
            sourceURL: nil,
            forumName: "LessWrong",
            anchor: anchor(0, 0)
        )
        await store.flush()

        let a = try XCTUnwrap(store.fileURL(for: "post-a"))
        let b = try XCTUnwrap(store.fileURL(for: "post-b"))
        XCTAssertNotEqual(a, b)
        XCTAssertEqual(store.notes.count, 2)
        XCTAssertNil(store.errorMessage)
    }

    func testDeletingANoteRemovesItsFileAndMarks() async throws {
        let (store, cleanup, notesRoot) = makeStore()
        defer { try? FileManager.default.removeItem(at: cleanup) }

        await store.loadIfNeeded()
        _ = await store.openOrCreateNote(
            postID: "post-1",
            title: "A post",
            sourceURL: nil,
            forumName: "LessWrong",
            anchor: anchor(0, 0)
        )
        await store.flush()
        let url = try XCTUnwrap(store.fileURL(for: "post-1"))

        let deleted = await store.deleteNote(postID: "post-1")
        XCTAssertTrue(deleted)
        XCTAssertNil(store.note(for: "post-1"))
        XCTAssertNil(store.fileURL(for: "post-1"))
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
        let remaining = try FileManager.default.contentsOfDirectory(atPath: notesRoot.path)
        XCTAssertTrue(remaining.isEmpty)
    }

    func testOversizedNoteIsRefusedWithoutWritingAFile() async throws {
        let cleanup = FileManager.default.temporaryDirectory
            .appendingPathComponent("PosteriorNotesTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: cleanup) }
        let notesRoot = cleanup.appendingPathComponent("Notes", isDirectory: true)
        let files = PostNoteFileStore(root: notesRoot, maximumFileBytes: 512)

        let start = Date(timeIntervalSince1970: 1_767_300_000)
        var note = PostNote(
            postID: "post-big",
            title: "Big note",
            sourceURL: nil,
            forumName: "LessWrong",
            createdAt: start,
            updatedAt: start
        )
        note.addEntry(
            anchor: anchor(0, 0),
            text: String(repeating: "x", count: 2_000),
            at: start
        )

        do {
            _ = try await files.upsert(note)
            XCTFail("expected the file-size bound to refuse this note")
        } catch PostNoteFileStoreError.fileTooLarge {
            // expected
        } catch {
            XCTFail("expected fileTooLarge, got \(error)")
        }

        let expected = notesRoot.appendingPathComponent(PostNoteNaming.fileName(title: "Big note"))
        XCTAssertFalse(FileManager.default.fileExists(atPath: expected.path))
    }

    func testCorruptAndUnsafeFilenamesAreLeftUntouched() async throws {
        let (store, cleanup, notesRoot) = makeStore()
        defer { try? FileManager.default.removeItem(at: cleanup) }

        await store.loadIfNeeded()
        _ = await store.openOrCreateNote(
            postID: "post-1",
            title: "A post",
            sourceURL: nil,
            forumName: "LessWrong",
            anchor: anchor(0, 0)
        )
        await store.flush()
        try FileManager.default.createDirectory(at: notesRoot, withIntermediateDirectories: true)
        let garbage = notesRoot.appendingPathComponent("notes: Broken.md")
        let unsafe = notesRoot.appendingPathComponent("stray.md")
        try Data("not markdown".utf8).write(to: garbage, options: .atomic)
        try Data("not a notes file".utf8).write(to: unsafe, options: .atomic)

        await store.reload()
        XCTAssertEqual(store.note(for: "post-1")?.entries.count, 1)
        XCTAssertNotNil(store.recoveryMessage)
        XCTAssertTrue(FileManager.default.fileExists(atPath: garbage.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: unsafe.path))
    }
}
