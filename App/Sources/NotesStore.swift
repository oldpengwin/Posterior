import Foundation
import Observation
import PosteriorCore

enum PostNoteFileStoreError: Error, Sendable {
    case unsafeFileName
    case unsafeDestination
    case fileNameCollision
    case fileTooLarge
}

enum NotesImportError: Error, Equatable, Sendable {
    case unsupportedFile
    case unreadableFile
    case tooLarge
    case noEntries
    case invalidNote
    case saveFailed

    var userMessage: String {
        switch self {
        case .unsupportedFile:
            return "Only Posterior note files (.md or .markdown) can be imported."
        case .unreadableFile:
            return "That file couldn’t be read. It may have moved or be unavailable."
        case .tooLarge:
            return "That note file is larger than the 8 MB import limit."
        case .noEntries:
            return "That note file contains no entries to import."
        case .invalidNote:
            return "That file isn’t a readable Posterior note. It may be corrupt or from another app."
        case .saveFailed:
            return "The imported note couldn’t be saved to this device. Try again."
        }
    }
}

enum NoteEntryDeletionOutcome: Equatable, Sendable {
    case deletedEntry(nextEntryID: UUID?)
    case deletedNote
    case notFound
    case failed
}

/// Owns the Notes directory and every block of disk IO. The main-actor store
/// keeps the observable model; this actor keeps writes serial, atomic, and
/// off the main thread.
actor PostNoteFileStore {
    struct LoadResult: Sendable {
        let notes: [PostNote]
        let fileNames: [String: String]
        let unreadableFileCount: Int
        let duplicateFileCount: Int
    }

    private let root: URL
    private let fileManager = FileManager.default
    private let maximumFileBytes: Int
    private var fileNames: [String: String] = [:]
    private var duplicateFileNames: [String: [String]] = [:]

    init(root: URL, maximumFileBytes: Int = 32 * 1024 * 1024) {
        self.root = root
        self.maximumFileBytes = maximumFileBytes
    }

    func load() throws -> LoadResult {
        try fileManager.createDirectory(at: root, withIntermediateDirectories: true)
        let urls = try fileManager.contentsOfDirectory(
            at: root,
            includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey],
            options: []
        ).sorted { $0.lastPathComponent < $1.lastPathComponent }

        var notesByPostID: [String: PostNote] = [:]
        var namesByPostID: [String: String] = [:]
        var duplicatesByPostID: [String: [String]] = [:]
        var unreadable = 0
        var duplicateCount = 0

        for url in urls {
            let name = url.lastPathComponent
            guard !name.hasPrefix("."), name.hasSuffix(".md") else { continue }
            guard PostNoteNaming.isSafeFileName(name) else {
                unreadable += 1
                continue
            }

            do {
                let values = try url.resourceValues(
                    forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]
                )
                guard values.isSymbolicLink != true, values.isRegularFile == true else {
                    unreadable += 1
                    continue
                }
                if let size = values.fileSize, size > maximumFileBytes {
                    unreadable += 1
                    continue
                }
                let data = try Data(contentsOf: url)
                let note = try PostNoteMarkdown.decode(String(decoding: data, as: UTF8.self))
                if let existing = notesByPostID[note.postID],
                   let existingName = namesByPostID[note.postID] {
                    duplicateCount += 1
                    if note.updatedAt > existing.updatedAt {
                        duplicatesByPostID[note.postID, default: []].append(existingName)
                        notesByPostID[note.postID] = note
                        namesByPostID[note.postID] = name
                    } else {
                        duplicatesByPostID[note.postID, default: []].append(name)
                    }
                } else {
                    notesByPostID[note.postID] = note
                    namesByPostID[note.postID] = name
                }
            } catch {
                unreadable += 1
                #if DEBUG
                OpenLog.stage("notes.load.skipped \(error)")
                #endif
            }
        }

        fileNames = namesByPostID
        duplicateFileNames = duplicatesByPostID
        return LoadResult(
            notes: Array(notesByPostID.values),
            fileNames: namesByPostID,
            unreadableFileCount: unreadable,
            duplicateFileCount: duplicateCount
        )
    }

    func upsert(_ note: PostNote) throws -> String {
        try fileManager.createDirectory(at: root, withIntermediateDirectories: true)
        let existing = fileNames[note.postID]
        let fileName: String
        if let existing,
           PostNoteNaming.isSafeFileName(existing),
           !PostNoteNaming.isLegacyFileName(existing) {
            fileName = existing
        } else {
            fileName = try availableFileName(for: note)
        }
        let destination = root.appendingPathComponent(fileName, isDirectory: false)
        try validateDestination(destination)

        let markdown = try PostNoteMarkdown.encode(note)
        let data = Data(markdown.utf8)
        guard data.count <= maximumFileBytes else {
            throw PostNoteFileStoreError.fileTooLarge
        }
        try data.write(to: destination, options: .atomic)

        // A legacy `notes: ...md` file is migrated by writing the new
        // `note - ...md` copy first. Only after that write is durable do we
        // remove the old file, so an interruption never loses the note.
        if let previous = existing, previous != fileName {
            let previousURL = root.appendingPathComponent(previous, isDirectory: false)
            if fileManager.fileExists(atPath: previousURL.path) {
                do {
                    try fileManager.removeItem(at: previousURL)
                } catch {
                    // The new copy is safe. Keep tracking the old path so a
                    // later delete removes both instead of silently stranding it.
                    duplicateFileNames[note.postID, default: []].append(previous)
                    #if DEBUG
                    OpenLog.stage("notes.migrate.removeFailed \(error)")
                    #endif
                }
            }
        }

        fileNames[note.postID] = fileName
        if var duplicates = duplicateFileNames[note.postID] {
            duplicates.removeAll { $0 == fileName }
            if duplicates.isEmpty {
                duplicateFileNames.removeValue(forKey: note.postID)
            } else {
                duplicateFileNames[note.postID] = duplicates
            }
        }
        return fileName
    }

    func remove(postID: String) throws {
        var candidates: [String] = []
        if let canonical = fileNames[postID] {
            candidates.append(canonical)
        }
        if let duplicates = duplicateFileNames[postID], !duplicates.isEmpty {
            // Extras first: if removing one of them fails, the canonical file is
            // still there and the note never looks deleted when it is not.
            candidates.insert(contentsOf: duplicates, at: 0)
        }

        for name in candidates {
            guard PostNoteNaming.isSafeFileName(name) else {
                throw PostNoteFileStoreError.unsafeFileName
            }
            let url = root.appendingPathComponent(name, isDirectory: false)
            if fileManager.fileExists(atPath: url.path) {
                try fileManager.removeItem(at: url)
            }
        }

        fileNames.removeValue(forKey: postID)
        duplicateFileNames.removeValue(forKey: postID)
    }

    private func availableFileName(for note: PostNote) throws -> String {
        if let existing = fileNames[note.postID],
           PostNoteNaming.isSafeFileName(existing),
           !PostNoteNaming.isLegacyFileName(existing) {
            return existing
        }

        // A legacy note may already have a copy under the newer name from an
        // earlier interrupted migration. Reuse that copy rather than creating
        // yet another file for the same post.
        if let duplicate = duplicateFileNames[note.postID]?.first(where: { name in
            PostNoteNaming.isSafeFileName(name)
                && !PostNoteNaming.isLegacyFileName(name)
                && fileManager.fileExists(
                    atPath: root.appendingPathComponent(name, isDirectory: false).path
                )
        }) {
            return duplicate
        }

        for attempt in 0..<500 {
            let candidate = PostNoteNaming.fileName(
                title: note.title,
                postID: note.postID,
                collisionIndex: attempt
            )
            guard PostNoteNaming.isSafeFileName(candidate) else {
                throw PostNoteFileStoreError.unsafeFileName
            }
            let occupiedByNote = fileNames.values.contains(candidate)
            let occupiedOnDisk = fileManager.fileExists(
                atPath: root.appendingPathComponent(candidate).path
            )
            if !occupiedByNote, !occupiedOnDisk {
                return candidate
            }
        }
        throw PostNoteFileStoreError.fileNameCollision
    }

    private func validateDestination(_ url: URL) throws {
        guard fileManager.fileExists(atPath: url.path) else { return }
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        guard values.isSymbolicLink != true, values.isRegularFile == true else {
            throw PostNoteFileStoreError.unsafeDestination
        }
    }
}

@MainActor
@Observable
final class NotesStore {
    static let maximumImportBytes = 8 * 1024 * 1024

    let storage: ReaderStorage
    let root: URL

    var notes: [PostNote] = []
    var isLoaded = false
    var isLoading = false
    var loadErrorMessage: String?
    var saveErrorMessage: String?
    var deleteErrorMessage: String?
    var recoveryMessage: String?

    var errorMessage: String? {
        loadErrorMessage ?? saveErrorMessage ?? deleteErrorMessage
    }

    @ObservationIgnored private let files: PostNoteFileStore
    @ObservationIgnored private var selectedEntryIDs: [String: UUID] = [:]
    @ObservationIgnored private var pendingSaves: [String: PostNote] = [:]
    @ObservationIgnored private var failedSaveIDs: Set<String> = []
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var saveChain: Task<Void, Never>?
    private var fileNames: [String: String] = [:]

    init(storage: ReaderStorage) {
        self.storage = storage
        let root = storage.supportRoot.appendingPathComponent(
            PostNoteNaming.directoryName,
            isDirectory: true
        )
        self.root = root
        self.files = PostNoteFileStore(root: root)
    }

    func note(for postID: String) -> PostNote? {
        notes.first { $0.postID == postID }
    }

    func sortedNotes() -> [PostNote] {
        notes.sorted { lhs, rhs in
            if lhs.updatedAt != rhs.updatedAt { return lhs.updatedAt > rhs.updatedAt }
            return lhs.displayTitle.localizedCaseInsensitiveCompare(rhs.displayTitle) == .orderedAscending
        }
    }

    /// The URL is the actual `.md` file the share sheet exports. It is nil
    /// until the first atomic save has placed the file on disk.
    func fileURL(for postID: String) -> URL? {
        guard let name = fileNames[postID], PostNoteNaming.isSafeFileName(name) else { return nil }
        let url = root.appendingPathComponent(name, isDirectory: false)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return url
    }

    func selectedEntryID(for postID: String) -> UUID? {
        guard let id = selectedEntryIDs[postID], note(for: postID)?.entry(withID: id) != nil else {
            return nil
        }
        return id
    }

    func selectEntry(postID: String, entryID: UUID) {
        guard note(for: postID)?.entry(withID: entryID) != nil else { return }
        selectedEntryIDs[postID] = entryID
    }

    func loadIfNeeded() async {
        if isLoaded { return }
        if let loadTask {
            await loadTask.value
            return
        }
        let task = Task { [weak self] in
            guard let self else { return }
            await self.loadNow()
        }
        loadTask = task
        await task.value
        loadTask = nil
    }

    func reload() async {
        await flush()
        // Reading the files again would replace newer in-memory text with the
        // older copy on disk. Never do that while a save is still failing.
        guard failedSaveIDs.isEmpty else {
            saveErrorMessage = "Notes couldn’t be saved to this device. Try again before reloading."
            return
        }
        loadTask?.cancel()
        loadTask = nil
        isLoaded = false
        loadErrorMessage = nil
        await loadIfNeeded()
    }

    private func loadNow() async {
        isLoading = true
        loadErrorMessage = nil
        defer { isLoading = false }

        do {
            let result = try await files.load()
            notes = result.notes.sorted { $0.updatedAt > $1.updatedAt }
            fileNames = result.fileNames
            var warnings: [String] = []
            if result.unreadableFileCount > 0 {
                warnings.append("\(result.unreadableFileCount) note file\(result.unreadableFileCount == 1 ? "" : "s") could not be read and were left untouched.")
            }
            if result.duplicateFileCount > 0 {
                warnings.append("More than one note file existed for \(result.duplicateFileCount) entr\(result.duplicateFileCount == 1 ? "y" : "ies"); the newest copy was opened.")
            }
            recoveryMessage = warnings.isEmpty ? nil : warnings.joined(separator: " ")
            isLoaded = true
        } catch {
            loadErrorMessage = "Your notes couldn’t be opened from this device. Try again."
            isLoaded = true
            #if DEBUG
            OpenLog.stage("notes.load.failed \(error)")
            #endif
        }
    }

    /// The edge-pull path. Opens the post's single note document, creating it
    /// when needed, and always appends a fresh timestamped entry at the captured
    /// reading anchor. It never reselects an earlier entry, so pulling the
    /// drawer in again from a reading position always starts a new entry.
    /// Selecting an existing yellow mark uses `selectEntry(postID:entryID:)`.
    @discardableResult
    func createEntryAtReadingAnchor(
        postID: String,
        title: String,
        sourceURL: String?,
        forumName: String,
        anchor: PostNoteAnchor,
        now: Date = Date()
    ) async -> UUID? {
        await loadIfNeeded()
        guard loadErrorMessage == nil else { return nil }

        if let index = notes.firstIndex(where: { $0.postID == postID }) {
            var note = notes[index]
            let entry = note.addEntry(anchor: anchor, at: now)
            notes[index] = note
            selectedEntryIDs[postID] = entry.id
            enqueueSave(note)
            return entry.id
        }

        var note = PostNote(
            postID: postID,
            title: title,
            sourceURL: sourceURL,
            forumName: forumName,
            createdAt: now,
            updatedAt: now
        )
        let entry = note.addEntry(anchor: anchor, at: now)
        notes.insert(note, at: 0)
        selectedEntryIDs[postID] = entry.id
        enqueueSave(note)
        return entry.id
    }

    /// Appends a timestamped entry at the supplied reading position. The new
    /// entry is never written over an existing one; the core sorts it in.
    @discardableResult
    func addEntry(
        postID: String,
        anchor: PostNoteAnchor,
        now: Date = Date()
    ) -> UUID? {
        guard let index = notes.firstIndex(where: { $0.postID == postID }) else { return nil }
        var note = notes[index]
        let entry = note.addEntry(anchor: anchor, at: now)
        notes[index] = note
        selectedEntryIDs[postID] = entry.id
        enqueueSave(note)
        return entry.id
    }

    func updateEntryText(
        postID: String,
        entryID: UUID,
        text: String,
        now: Date = Date()
    ) {
        guard let index = notes.firstIndex(where: { $0.postID == postID }) else { return }
        guard notes[index].updateEntryText(id: entryID, text: text, at: now) else { return }
        enqueueSave(notes[index])
    }

    @discardableResult
    func appendTranscript(
        postID: String,
        entryID: UUID,
        transcript: String,
        now: Date = Date()
    ) -> Bool {
        guard let index = notes.firstIndex(where: { $0.postID == postID }) else { return false }
        guard notes[index].appendTranscript(transcript, to: entryID, at: now) else { return false }
        selectedEntryIDs[postID] = entryID
        enqueueSave(notes[index])
        return true
    }

    /// Deletes exactly one entry and leaves every other entry untouched.
    /// Deleting the final entry deletes the note file and its marks, so a note
    /// can never become an unreachable empty document.
    @discardableResult
    func deleteEntry(
        postID: String,
        entryID: UUID,
        now: Date = Date()
    ) async -> NoteEntryDeletionOutcome {
        await flush()
        guard let index = notes.firstIndex(where: { $0.postID == postID }),
              let removed = notes[index].entry(withID: entryID) else {
            return .notFound
        }

        if notes[index].entries.count == 1 {
            return await deleteNote(postID: postID) ? .deletedNote : .failed
        }

        guard notes[index].removeEntry(id: entryID, at: now) else { return .notFound }
        let next = nearestEntry(in: notes[index], to: removed.anchor)?.id
        if selectedEntryIDs[postID] == entryID || selectedEntryIDs[postID] == nil {
            selectedEntryIDs[postID] = next
        }
        enqueueSave(notes[index])
        return .deletedEntry(nextEntryID: next)
    }

    /// Imports a Posterior Markdown note chosen by the user. The file is read
    /// with a size cap, decoded from its lossless structured block, merged into
    /// an existing note for the same post (never dropping local entries), and
    /// saved through the same single-file-per-post store.
    func importNote(from url: URL) async -> Result<PostNote, NotesImportError> {
        await loadIfNeeded()
        guard loadErrorMessage == nil else { return .failure(.unreadableFile) }

        let extensionName = url.pathExtension.lowercased()
        guard extensionName == "md" || extensionName == "markdown" else {
            return .failure(.unsupportedFile)
        }

        let scoped = url.startAccessingSecurityScopedResource()
        defer {
            if scoped { url.stopAccessingSecurityScopedResource() }
        }

        let data: Data
        do {
            let values = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            guard values.isRegularFile == true else { return .failure(.unreadableFile) }
            if let size = values.fileSize, size > Self.maximumImportBytes {
                return .failure(.tooLarge)
            }
            // Read through a capped handle so a missing or lying file-size
            // attribute cannot pull an unbounded file into memory.
            let handle = try FileHandle(forReadingFrom: url)
            defer { try? handle.close() }
            data = try handle.read(upToCount: Self.maximumImportBytes + 1) ?? Data()
        } catch {
            return .failure(.unreadableFile)
        }
        guard data.count <= Self.maximumImportBytes else { return .failure(.tooLarge) }
        guard let markdown = String(data: data, encoding: .utf8) else {
            return .failure(.invalidNote)
        }

        let imported: PostNote
        do {
            imported = try PostNoteMarkdown.decode(markdown)
        } catch {
            return .failure(.invalidNote)
        }
        guard !imported.entries.isEmpty else { return .failure(.noEntries) }

        let merged = mergeImported(imported)
        if let index = notes.firstIndex(where: { $0.postID == merged.postID }) {
            notes[index] = merged
        } else {
            notes.insert(merged, at: 0)
        }
        if let selected = selectedEntryIDs[merged.postID],
           merged.entry(withID: selected) != nil {
            // Keep a still-valid selection.
        } else {
            selectedEntryIDs[merged.postID] = merged.orderedEntries.first?.id
        }
        enqueueSave(merged)
        await flush()
        if failedSaveIDs.contains(merged.postID) {
            return .failure(.saveFailed)
        }
        return .success(merged)
    }

    private func mergeImported(_ imported: PostNote) -> PostNote {
        guard let existing = note(for: imported.postID) else { return imported }

        var entriesByID: [UUID: PostNoteEntry] = [:]
        for entry in existing.entries {
            entriesByID[entry.id] = entry
        }
        for entry in imported.entries {
            guard let current = entriesByID[entry.id] else {
                entriesByID[entry.id] = entry
                continue
            }
            if entry.updatedAt > current.updatedAt {
                entriesByID[entry.id] = entry
            }
        }

        let existingTitle = existing.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let existingForum = existing.forumName.trimmingCharacters(in: .whitespacesAndNewlines)
        return PostNote(
            postID: existing.postID,
            title: existingTitle.isEmpty ? imported.title : existing.title,
            sourceURL: Self.nonEmpty(existing.sourceURL) ?? Self.nonEmpty(imported.sourceURL),
            forumName: existingForum.isEmpty ? imported.forumName : existing.forumName,
            createdAt: min(existing.createdAt, imported.createdAt),
            updatedAt: max(existing.updatedAt, imported.updatedAt),
            entries: Array(entriesByID.values)
        )
    }

    private static func nonEmpty(_ value: String?) -> String? {
        guard let value,
              !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        return value
    }

    @discardableResult
    func deleteNote(postID: String) async -> Bool {
        await flush()
        guard let index = notes.firstIndex(where: { $0.postID == postID }) else { return false }

        do {
            try await files.remove(postID: postID)
            notes.remove(at: index)
            selectedEntryIDs.removeValue(forKey: postID)
            fileNames.removeValue(forKey: postID)
            failedSaveIDs.remove(postID)
            pendingSaves.removeValue(forKey: postID)
            deleteErrorMessage = nil
            if failedSaveIDs.isEmpty {
                saveErrorMessage = nil
            }
            return true
        } catch {
            deleteErrorMessage = "That note couldn’t be deleted from this device. Try again."
            #if DEBUG
            OpenLog.stage("notes.delete.failed \(error)")
            #endif
            return false
        }
    }

    /// Waits until every queued note write has reached disk or failed. Used
    /// before closing an editor, sharing the file, reloading, and deleting.
    func flush() async {
        while true {
            if let saveChain {
                await saveChain.value
            } else if !pendingSaves.isEmpty {
                startSaveChainIfNeeded()
            } else {
                return
            }
        }
    }

    func retryFailedSaves() {
        guard !failedSaveIDs.isEmpty else { return }
        for postID in failedSaveIDs {
            if let note = note(for: postID) {
                pendingSaves[postID] = note
            }
        }
        startSaveChainIfNeeded()
    }

    private func enqueueSave(_ note: PostNote) {
        pendingSaves[note.postID] = note
        startSaveChainIfNeeded()
    }

    private func startSaveChainIfNeeded() {
        guard saveChain == nil, !pendingSaves.isEmpty else { return }
        saveChain = Task { [weak self] in
            guard let self else { return }
            await self.drainPendingSaves()
        }
    }

    private func drainPendingSaves() async {
        while !pendingSaves.isEmpty {
            let batch = pendingSaves
            pendingSaves.removeAll()

            for (postID, snapshot) in batch {
                do {
                    let name = try await files.upsert(snapshot)
                    fileNames[postID] = name
                    failedSaveIDs.remove(postID)
                    if failedSaveIDs.isEmpty {
                        saveErrorMessage = nil
                    }
                } catch PostNoteFileStoreError.fileTooLarge {
                    failedSaveIDs.insert(postID)
                    saveErrorMessage = "This note is too large to save. Shorten it and try again."
                    #if DEBUG
                    OpenLog.stage("notes.save.tooLarge \(postID)")
                    #endif
                } catch {
                    failedSaveIDs.insert(postID)
                    saveErrorMessage = "Notes couldn’t be saved to this device. Try again."
                    #if DEBUG
                    OpenLog.stage("notes.save.failed \(error)")
                    #endif
                }
            }
        }
        saveChain = nil
    }

    private func nearestEntry(in note: PostNote, to anchor: PostNoteAnchor) -> PostNoteEntry? {
        note.entries.min { lhs, rhs in
            let leftBlockDelta = abs(lhs.anchor.blockIndex - anchor.blockIndex)
            let rightBlockDelta = abs(rhs.anchor.blockIndex - anchor.blockIndex)
            if leftBlockDelta != rightBlockDelta { return leftBlockDelta < rightBlockDelta }

            let leftOffsetDelta = abs(lhs.anchor.characterOffset - anchor.characterOffset)
            let rightOffsetDelta = abs(rhs.anchor.characterOffset - anchor.characterOffset)
            if leftOffsetDelta != rightOffsetDelta { return leftOffsetDelta < rightOffsetDelta }

            if lhs.createdAt != rhs.createdAt { return lhs.createdAt > rhs.createdAt }
            return lhs.id.uuidString < rhs.id.uuidString
        }
    }
}
