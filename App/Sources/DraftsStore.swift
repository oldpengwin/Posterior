import Foundation
import Observation

struct DraftRecord: Codable, Identifiable, Hashable, Sendable {
    let localID: UUID
    var serverID: String?
    var title: String
    var markdown: String
    var updatedAt: Date
    var originalEditorType: String?
    var isPending: Bool

    var id: UUID { localID }

    var displayTitle: String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Untitled Draft" : trimmed
    }
}

/// A tiny async mutex. Draft saves for the same local record must never overlap:
/// two simultaneous creates would either duplicate the server draft or let the
/// older response overwrite the newer edit.
actor DraftSaveGate {
    private var available = true
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func acquire() async {
        if available {
            available = false
            return
        }
        await withCheckedContinuation { continuation in
            waiters.append(continuation)
        }
    }

    func release() {
        if waiters.isEmpty {
            available = true
        } else {
            waiters.removeFirst().resume()
        }
    }
}

@MainActor
@Observable
final class DraftsStore {
    let api: ForumAPI
    let storage: ReaderStorage

    var drafts: [DraftRecord] = []
    var isLoading = false
    var isSyncing = false
    var hasLoaded = false
    var errorMessage: String?
    var syncWarning: String?

    private(set) var forum: Forum
    private var localSaveTask: Task<Void, Never>?
    private var generation = 0
    @ObservationIgnored private var saveGates: [UUID: DraftSaveGate] = [:]

    init(api: ForumAPI, storage: ReaderStorage, forum: Forum) {
        self.api = api
        self.storage = storage
        self.forum = forum
    }

    func record(for id: UUID) -> DraftRecord? {
        drafts.first { $0.localID == id }
    }

    func load(authenticated: Bool) async {
        guard !isLoading else { return }
        isLoading = true
        generation += 1
        let currentGeneration = generation
        errorMessage = nil
        syncWarning = nil

        do {
            let local = try await storage.loadDrafts(for: forum)
            guard currentGeneration == generation else { return }
            drafts = local
        } catch {
            guard currentGeneration == generation else { return }
            errorMessage = "Draft recovery data could not be read."
        }

        guard currentGeneration == generation else { return }
        if authenticated {
            do {
                let serverDrafts = try await api.drafts(limit: 200, offset: 0)
                guard currentGeneration == generation else { return }
                merge(serverDrafts)
                try await storage.saveDrafts(drafts, for: forum)
                guard currentGeneration == generation else { return }
            } catch let error as APIError {
                guard currentGeneration == generation else { return }
                syncWarning = "Couldn’t refresh drafts from \(forum.accountName). Showing copies on this device. \(error.userMessage)"
            } catch {
                guard currentGeneration == generation else { return }
                syncWarning = "Couldn’t refresh drafts from \(forum.accountName). Showing copies on this device."
            }
        }

        guard currentGeneration == generation else { return }
        hasLoaded = true
        isLoading = false
    }

    func switchForum(_ newForum: Forum) async {
        guard newForum != forum else { return }
        localSaveTask?.cancel()
        localSaveTask = nil
        generation += 1
        if hasLoaded, !isLoading {
            await persist()
        }
        forum = newForum
        drafts = []
        hasLoaded = false
        isLoading = false
        isSyncing = false
        errorMessage = nil
        syncWarning = nil
    }

    @discardableResult
    func createNew(authenticated: Bool) async -> UUID? {
        guard authenticated else { return nil }
        let draft = DraftRecord(
            localID: UUID(),
            serverID: nil,
            title: "Untitled Draft",
            markdown: "",
            updatedAt: Date(),
            originalEditorType: "markdown",
            isPending: true
        )
        drafts.insert(draft, at: 0)
        await persist()
        return draft.localID
    }

    func edit(localID: UUID, title: String, markdown: String) {
        guard let index = drafts.firstIndex(where: { $0.localID == localID }) else { return }
        if drafts[index].title == title && drafts[index].markdown == markdown { return }
        drafts[index].title = title
        drafts[index].markdown = markdown
        drafts[index].isPending = true
        drafts[index].updatedAt = Date()
        scheduleLocalSave()
    }

    @discardableResult
    func save(localID: UUID, authenticated: Bool) async -> Bool {
        guard authenticated else { return false }
        guard drafts.contains(where: { $0.localID == localID }) else { return false }

        let gate: DraftSaveGate
        if let existing = saveGates[localID] {
            gate = existing
        } else {
            gate = DraftSaveGate()
            saveGates[localID] = gate
        }
        await gate.acquire()
        defer { Task { await gate.release() } }
        errorMessage = nil

        // Capture after acquiring the per-record gate: the content this save
        // actually sends is the content that may be cleared from pending.
        guard let index = drafts.firstIndex(where: { $0.localID == localID }) else { return false }
        let snapshot = drafts[index]
        let serverID = snapshot.serverID
        let title = snapshot.title
        let markdown = snapshot.markdown

        do {
            let serverPost: LWPost
            if let serverID {
                serverPost = try await api.updateDraft(
                    id: serverID,
                    title: title,
                    markdown: markdown
                )
            } else {
                serverPost = try await api.createDraft(
                    title: title,
                    markdown: markdown
                )
            }
            guard let currentIndex = drafts.firstIndex(where: { $0.localID == localID }) else { return false }
            let current = drafts[currentIndex]
            if current.serverID == serverID,
               current.title == title,
               current.markdown == markdown {
                // This is still the version we sent: it is now synced.
                drafts[currentIndex].serverID = serverPost.id
                drafts[currentIndex].title = serverPost.title
                drafts[currentIndex].originalEditorType = serverPost.contents?.originalContents?.type ?? "markdown"
                drafts[currentIndex].updatedAt = serverPost.modifiedAt ?? Date()
                drafts[currentIndex].isPending = false
            } else {
                // The user edited while the request was in flight. Keep the
                // local title/markdown/timestamp and pending flag; only merge
                // the server identity so the next save updates that draft.
                drafts[currentIndex].serverID = serverPost.id
                if drafts[currentIndex].originalEditorType == nil {
                    drafts[currentIndex].originalEditorType = serverPost.contents?.originalContents?.type ?? "markdown"
                }
            }
            await persist()
            return true
        } catch let error as APIError {
            errorMessage = error.userMessage
            return false
        } catch {
            errorMessage = "That draft could not be saved to \(forum.accountName)."
            return false
        }
    }

    func syncPending(authenticated: Bool) async {
        guard authenticated, !isSyncing else { return }
        isSyncing = true
        defer { isSyncing = false }
        syncWarning = nil

        let pending = drafts.filter(\.isPending)
        for record in pending {
            let saved = await save(localID: record.localID, authenticated: true)
            if !saved {
                syncWarning = "Some drafts couldn’t be synced. They remain on this device."
                break
            }
        }
    }

    func flushLocal() async {
        localSaveTask?.cancel()
        await persist()
    }

    func reset() async {
        localSaveTask?.cancel()
        localSaveTask = nil
        generation += 1
        drafts = []
        hasLoaded = false
        isLoading = false
        isSyncing = false
        errorMessage = nil
        syncWarning = nil
        do {
            try await storage.clearDrafts(for: forum)
        } catch {
            errorMessage = "Draft recovery data could not be cleared from this device."
        }
    }

    private func merge(_ serverPosts: [LWPost]) {
        for post in serverPosts {
            let markdown = post.contents?.markdown ?? ""
            let editorType = post.contents?.originalContents?.type
            let updatedAt = post.modifiedAt ?? post.postedAt ?? Date()
            if let index = drafts.firstIndex(where: { $0.serverID == post.id }) {
                if drafts[index].isPending { continue }
                drafts[index].title = post.title
                drafts[index].markdown = markdown
                drafts[index].originalEditorType = editorType
                drafts[index].updatedAt = updatedAt
            } else {
                drafts.append(DraftRecord(
                    localID: UUID(),
                    serverID: post.id,
                    title: post.title,
                    markdown: markdown,
                    updatedAt: updatedAt,
                    originalEditorType: editorType,
                    isPending: false
                ))
            }
        }
        drafts.sort { $0.updatedAt > $1.updatedAt }
    }

    private func scheduleLocalSave() {
        localSaveTask?.cancel()
        localSaveTask = Task { [weak self] in
            do {
                try await Task.sleep(for: .milliseconds(350))
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            await self?.persist()
        }
    }

    private func persist() async {
        do {
            try await storage.saveDrafts(drafts, for: forum)
        } catch {
            errorMessage = "Draft recovery data could not be written to this device."
        }
    }
}
