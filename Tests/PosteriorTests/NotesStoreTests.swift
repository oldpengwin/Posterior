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

    private func noteFileNames(in root: URL) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: root.path).sorted()
    }

    private func write(_ note: PostNote, to url: URL) throws {
        let markdown = try PostNoteMarkdown.encode(note)
        try Data(markdown.utf8).write(to: url, options: .atomic)
    }

    func testOpeningTheSamePostTwiceAddsANewEntryAndReusesTheFile() async throws {
        let (store, cleanup, notesRoot) = makeStore()
        defer { try? FileManager.default.removeItem(at: cleanup) }

        await store.loadIfNeeded()
        let first = await store.createEntryAtReadingAnchor(
            postID: "post-1",
            title: "A post",
            sourceURL: "https://www.lesswrong.com/posts/post-1",
            forumName: "LessWrong",
            anchor: anchor(2, 10)
        )
        let firstID = try XCTUnwrap(first)
        store.updateEntryText(postID: "post-1", entryID: firstID, text: "The first thought.")

        let second = await store.createEntryAtReadingAnchor(
            postID: "post-1",
            title: "A post",
            sourceURL: "https://www.lesswrong.com/posts/post-1",
            forumName: "LessWrong",
            anchor: anchor(8, 0)
        )
        let secondID = try XCTUnwrap(second)

        XCTAssertNotEqual(firstID, secondID)
        XCTAssertEqual(store.note(for: "post-1")?.entries.count, 2)
        XCTAssertEqual(store.selectedEntryID(for: "post-1"), secondID)
        XCTAssertEqual(store.note(for: "post-1")?.entry(withID: firstID)?.text, "The first thought.")

        await store.flush()
        XCTAssertNil(store.errorMessage)
        XCTAssertEqual(try noteFileNames(in: notesRoot), ["note - A post.md"])
        let url = try XCTUnwrap(store.fileURL(for: "post-1"))
        let decoded = try PostNoteMarkdown.decode(try String(contentsOf: url, encoding: .utf8))
        XCTAssertEqual(decoded.entries.count, 2)
        XCTAssertEqual(decoded.entry(withID: firstID)?.text, "The first thought.")
    }

    func testNewEntryDoesNotOverwriteTheOldEntryOnDisk() async throws {
        let (store, cleanup, _) = makeStore()
        defer { try? FileManager.default.removeItem(at: cleanup) }

        await store.loadIfNeeded()
        let opened = await store.createEntryAtReadingAnchor(
            postID: "post-1",
            title: "A post",
            sourceURL: nil,
            forumName: "LessWrong",
            anchor: anchor(2, 10)
        )
        let entryID = try XCTUnwrap(opened)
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
        let opened = await store.createEntryAtReadingAnchor(
            postID: "post-1",
            title: "A post",
            sourceURL: nil,
            forumName: "LessWrong",
            anchor: anchor(0, 4)
        )
        let entryID = try XCTUnwrap(opened)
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
        _ = await store.createEntryAtReadingAnchor(
            postID: "post-a",
            title: "Same title",
            sourceURL: nil,
            forumName: "LessWrong",
            anchor: anchor(0, 0)
        )
        _ = await store.createEntryAtReadingAnchor(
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
        let names = Set([a.lastPathComponent, b.lastPathComponent])
        XCTAssertTrue(names.contains("note - Same title.md"))
        XCTAssertTrue(names.contains { $0.hasPrefix("note - Same title [post-") })
        XCTAssertTrue(names.allSatisfy { $0.hasSuffix(".md") })
        XCTAssertEqual(store.notes.count, 2)
        XCTAssertNil(store.errorMessage)
    }

    func testDeletingANoteRemovesItsFileAndMarks() async throws {
        let (store, cleanup, notesRoot) = makeStore()
        defer { try? FileManager.default.removeItem(at: cleanup) }

        await store.loadIfNeeded()
        _ = await store.createEntryAtReadingAnchor(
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
        XCTAssertTrue(try noteFileNames(in: notesRoot).isEmpty)
    }

    func testDeletingOneEntryKeepsTheOtherEntries() async throws {
        let (store, cleanup, _) = makeStore()
        defer { try? FileManager.default.removeItem(at: cleanup) }

        await store.loadIfNeeded()
        let first = await store.createEntryAtReadingAnchor(
            postID: "post-1",
            title: "A post",
            sourceURL: nil,
            forumName: "LessWrong",
            anchor: anchor(1, 0)
        )
        let firstID = try XCTUnwrap(first)
        store.updateEntryText(postID: "post-1", entryID: firstID, text: "First entry.")
        let secondID = try XCTUnwrap(store.addEntry(postID: "post-1", anchor: anchor(3, 0)))
        store.updateEntryText(postID: "post-1", entryID: secondID, text: "Second entry.")
        await store.flush()

        let outcome = await store.deleteEntry(postID: "post-1", entryID: firstID)
        XCTAssertEqual(outcome, .deletedEntry(nextEntryID: secondID))
        XCTAssertEqual(store.note(for: "post-1")?.entries.map(\.id), [secondID])
        XCTAssertEqual(store.note(for: "post-1")?.entry(withID: secondID)?.text, "Second entry.")
        await store.flush()
        XCTAssertNil(store.errorMessage)

        let url = try XCTUnwrap(store.fileURL(for: "post-1"))
        let decoded = try PostNoteMarkdown.decode(try String(contentsOf: url, encoding: .utf8))
        XCTAssertEqual(decoded.entries.map(\.id), [secondID])
    }

    func testDeletingTheLastEntryDeletesTheNoteAndItsFile() async throws {
        let (store, cleanup, notesRoot) = makeStore()
        defer { try? FileManager.default.removeItem(at: cleanup) }

        await store.loadIfNeeded()
        let opened = await store.createEntryAtReadingAnchor(
            postID: "post-1",
            title: "A post",
            sourceURL: nil,
            forumName: "LessWrong",
            anchor: anchor(1, 0)
        )
        let entryID = try XCTUnwrap(opened)
        await store.flush()

        let outcome = await store.deleteEntry(postID: "post-1", entryID: entryID)
        XCTAssertEqual(outcome, .deletedNote)
        XCTAssertNil(store.note(for: "post-1"))
        XCTAssertNil(store.fileURL(for: "post-1"))
        XCTAssertTrue(try noteFileNames(in: notesRoot).isEmpty)
    }

    func testLegacyNotesFileLoadsAndMigratesToTheNewNameOnSave() async throws {
        let (store, cleanup, notesRoot) = makeStore()
        defer { try? FileManager.default.removeItem(at: cleanup) }

        try FileManager.default.createDirectory(at: notesRoot, withIntermediateDirectories: true)
        let start = Date(timeIntervalSince1970: 1_767_300_000)
        var legacy = PostNote(
            postID: "post-1",
            title: "A post",
            sourceURL: "https://www.lesswrong.com/posts/post-1",
            forumName: "LessWrong",
            createdAt: start,
            updatedAt: start
        )
        _ = legacy.addEntry(anchor: anchor(1, 0), text: "Legacy thought.", at: start)
        let legacyURL = notesRoot.appendingPathComponent("notes: A post.md")
        try write(legacy, to: legacyURL)

        await store.loadIfNeeded()
        XCTAssertEqual(store.note(for: "post-1")?.entries.count, 1)
        XCTAssertEqual(store.fileURL(for: "post-1")?.lastPathComponent, "notes: A post.md")

        _ = await store.createEntryAtReadingAnchor(
            postID: "post-1",
            title: "A post",
            sourceURL: nil,
            forumName: "LessWrong",
            anchor: anchor(4, 0)
        )
        await store.flush()

        XCTAssertNil(store.errorMessage)
        XCTAssertEqual(try noteFileNames(in: notesRoot), ["note - A post.md"])
        let url = try XCTUnwrap(store.fileURL(for: "post-1"))
        XCTAssertEqual(url.lastPathComponent, "note - A post.md")
        let decoded = try PostNoteMarkdown.decode(try String(contentsOf: url, encoding: .utf8))
        XCTAssertEqual(decoded.entries.count, 2)
        XCTAssertEqual(decoded.entries.first?.text, "Legacy thought.")
    }

    func testImportAddsANewNoteAndSavesItWithTheNewName() async throws {
        let (store, cleanup, notesRoot) = makeStore()
        defer { try? FileManager.default.removeItem(at: cleanup) }

        let incoming = cleanup.appendingPathComponent("Incoming", isDirectory: true)
        try FileManager.default.createDirectory(at: incoming, withIntermediateDirectories: true)
        let start = Date(timeIntervalSince1970: 1_767_300_000)
        var imported = PostNote(
            postID: "post-import",
            title: "Imported post",
            sourceURL: "https://www.lesswrong.com/posts/post-import",
            forumName: "LessWrong",
            createdAt: start,
            updatedAt: start
        )
        let entry = imported.addEntry(anchor: anchor(1, 0), text: "Imported thought.", at: start)
        let sourceURL = incoming.appendingPathComponent("export.md")
        try write(imported, to: sourceURL)

        await store.loadIfNeeded()
        let result = await store.importNote(from: sourceURL)
        let note = try result.get()
        XCTAssertEqual(note.postID, "post-import")
        XCTAssertEqual(store.note(for: "post-import")?.sourceURL, "https://www.lesswrong.com/posts/post-import")
        XCTAssertEqual(store.selectedEntryID(for: "post-import"), entry.id)

        await store.flush()
        XCTAssertNil(store.errorMessage)
        XCTAssertEqual(try noteFileNames(in: notesRoot), ["note - Imported post.md"])
        let saved = try XCTUnwrap(store.fileURL(for: "post-import"))
        let decoded = try PostNoteMarkdown.decode(try String(contentsOf: saved, encoding: .utf8))
        XCTAssertEqual(decoded.entry(withID: entry.id)?.text, "Imported thought.")
    }

    func testImportMergesIntoAnExistingNoteWithoutLosingEitherSide() async throws {
        let (store, cleanup, notesRoot) = makeStore()
        defer { try? FileManager.default.removeItem(at: cleanup) }

        let start = Date(timeIntervalSince1970: 1_767_300_000)
        await store.loadIfNeeded()
        let local = await store.createEntryAtReadingAnchor(
            postID: "post-1",
            title: "A post",
            sourceURL: nil,
            forumName: "LessWrong",
            anchor: anchor(1, 0),
            now: start
        )
        let localID = try XCTUnwrap(local)
        store.updateEntryText(
            postID: "post-1",
            entryID: localID,
            text: "Local thought.",
            now: start.addingTimeInterval(5)
        )
        await store.flush()
        let localEntry = try XCTUnwrap(store.note(for: "post-1")?.entry(withID: localID))

        let incoming = cleanup.appendingPathComponent("Incoming", isDirectory: true)
        try FileManager.default.createDirectory(at: incoming, withIntermediateDirectories: true)
        let importedEntry = PostNoteEntry(
            id: localID,
            text: "Imported newer thought.",
            createdAt: localEntry.createdAt,
            updatedAt: localEntry.updatedAt.addingTimeInterval(60),
            anchor: localEntry.anchor
        )
        var imported = PostNote(
            postID: "post-1",
            title: "A post",
            sourceURL: "https://www.lesswrong.com/posts/post-1",
            forumName: "LessWrong",
            createdAt: start.addingTimeInterval(30),
            updatedAt: start.addingTimeInterval(90),
            entries: [importedEntry]
        )
        let secondEntry = imported.addEntry(
            anchor: anchor(5, 0),
            text: "Imported second entry.",
            at: start.addingTimeInterval(90)
        )
        let sourceURL = incoming.appendingPathComponent("export.md")
        try write(imported, to: sourceURL)

        let result = await store.importNote(from: sourceURL)
        _ = try result.get()
        let note = try XCTUnwrap(store.note(for: "post-1"))
        XCTAssertEqual(note.entries.count, 2)
        XCTAssertEqual(note.entry(withID: localID)?.text, "Imported newer thought.")
        XCTAssertEqual(note.entry(withID: secondEntry.id)?.text, "Imported second entry.")
        XCTAssertEqual(note.sourceURL, "https://www.lesswrong.com/posts/post-1")

        await store.flush()
        XCTAssertNil(store.errorMessage)
        XCTAssertEqual(try noteFileNames(in: notesRoot), ["note - A post.md"])
    }

    func testImportRejectsCorruptUnsupportedAndOversizedFiles() async throws {
        let (store, cleanup, _) = makeStore()
        defer { try? FileManager.default.removeItem(at: cleanup) }

        let incoming = cleanup.appendingPathComponent("Incoming", isDirectory: true)
        try FileManager.default.createDirectory(at: incoming, withIntermediateDirectories: true)
        let corrupt = incoming.appendingPathComponent("corrupt.md")
        try Data("not a posterior note".utf8).write(to: corrupt, options: .atomic)
        let unsupported = incoming.appendingPathComponent("plain.txt")
        try Data("not a note".utf8).write(to: unsupported, options: .atomic)
        let oversized = incoming.appendingPathComponent("huge.md")
        try Data(repeating: 0x78, count: NotesStore.maximumImportBytes + 1)
            .write(to: oversized, options: .atomic)

        await store.loadIfNeeded()

        switch await store.importNote(from: corrupt) {
        case .success:
            XCTFail("corrupt markdown must not import")
        case .failure(let error):
            XCTAssertEqual(error, .invalidNote)
        }
        switch await store.importNote(from: unsupported) {
        case .success:
            XCTFail("an unsupported extension must not import")
        case .failure(let error):
            XCTAssertEqual(error, .unsupportedFile)
        }
        switch await store.importNote(from: oversized) {
        case .success:
            XCTFail("a file over the import cap must not import")
        case .failure(let error):
            XCTAssertEqual(error, .tooLarge)
        }
        XCTAssertTrue(store.notes.isEmpty)
    }

    func testImportedNoteSupportsPerEntryDeleteAndGlobalDelete() async throws {
        let (store, cleanup, notesRoot) = makeStore()
        defer { try? FileManager.default.removeItem(at: cleanup) }

        let incoming = cleanup.appendingPathComponent("Incoming", isDirectory: true)
        try FileManager.default.createDirectory(at: incoming, withIntermediateDirectories: true)
        let start = Date(timeIntervalSince1970: 1_767_300_000)
        var imported = PostNote(
            postID: "post-delete",
            title: "Delete me",
            sourceURL: "https://www.lesswrong.com/posts/post-delete",
            forumName: "LessWrong",
            createdAt: start,
            updatedAt: start
        )
        let first = imported.addEntry(anchor: anchor(1, 0), text: "First.", at: start)
        let second = imported.addEntry(anchor: anchor(3, 0), text: "Second.", at: start)
        let sourceURL = incoming.appendingPathComponent("delete-me.md")
        try write(imported, to: sourceURL)

        await store.loadIfNeeded()
        let result = await store.importNote(from: sourceURL)
        let importedNote = try result.get()

        let outcome = await store.deleteEntry(postID: "post-delete", entryID: first.id)
        XCTAssertEqual(outcome, .deletedEntry(nextEntryID: second.id))
        XCTAssertEqual(store.note(for: "post-delete")?.entries.map(\.id), [second.id])
        XCTAssertEqual(importedNote.sourceURL, "https://www.lesswrong.com/posts/post-delete")

        let deleted = await store.deleteNote(postID: "post-delete")
        XCTAssertTrue(deleted)
        XCTAssertNil(store.note(for: "post-delete"))
        XCTAssertTrue(try noteFileNames(in: notesRoot).isEmpty)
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
        _ = await store.createEntryAtReadingAnchor(
            postID: "post-1",
            title: "A post",
            sourceURL: nil,
            forumName: "LessWrong",
            anchor: anchor(0, 0)
        )
        await store.flush()
        try FileManager.default.createDirectory(at: notesRoot, withIntermediateDirectories: true)
        let legacyGarbage = notesRoot.appendingPathComponent("notes: Broken.md")
        let newGarbage = notesRoot.appendingPathComponent("note - Broken.md")
        let unsafe = notesRoot.appendingPathComponent("stray.md")
        try Data("not markdown".utf8).write(to: legacyGarbage, options: .atomic)
        try Data("not markdown".utf8).write(to: newGarbage, options: .atomic)
        try Data("not a notes file".utf8).write(to: unsafe, options: .atomic)

        await store.reload()
        XCTAssertEqual(store.note(for: "post-1")?.entries.count, 1)
        XCTAssertNotNil(store.recoveryMessage)
        XCTAssertTrue(FileManager.default.fileExists(atPath: legacyGarbage.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: newGarbage.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: unsafe.path))
    }
}
