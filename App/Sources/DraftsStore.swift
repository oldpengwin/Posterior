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

@MainActor
@Observable
final class DraftsStore {
    let api: LessWrongAPI
    let storage: ReaderStorage

    var drafts: [DraftRecord] = []
    var isLoading = false
    var isSyncing = false
    var hasLoaded = false
    var errorMessage: String?
    var syncWarning: String?

    private var localSaveTask: Task<Void, Never>?

    init(api: LessWrongAPI, storage: ReaderStorage) {
        self.api = api
        self.storage = storage
    }

    func record(for id: UUID) -> DraftRecord? {
        drafts.first { $0.localID == id }
    }

    func load(authenticated: Bool) async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        errorMessage = nil
        syncWarning = nil

        do {
            drafts = try await storage.loadDrafts()
        } catch {
            errorMessage = "Draft recovery data could not be read."
        }

        guard authenticated else {
            hasLoaded = true
            return
        }

        do {
            let serverDrafts = try await api.drafts(limit: 200, offset: 0)
            merge(serverDrafts)
            try await storage.saveDrafts(drafts)
            hasLoaded = true
        } catch let error as APIError {
            syncWarning = "Couldn’t refresh drafts from LessWrong. Showing copies on this device. \(error.userMessage)"
            hasLoaded = true
        } catch {
            syncWarning = "Couldn’t refresh drafts from LessWrong. Showing copies on this device."
            hasLoaded = true
        }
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
        guard let index = drafts.firstIndex(where: { $0.localID == localID }) else { return false }
        errorMessage = nil

        do {
            let serverPost: LWPost
            if let serverID = drafts[index].serverID {
                serverPost = try await api.updateDraft(
                    id: serverID,
                    title: drafts[index].title,
                    markdown: drafts[index].markdown
                )
            } else {
                serverPost = try await api.createDraft(
                    title: drafts[index].title,
                    markdown: drafts[index].markdown
                )
            }
            guard let currentIndex = drafts.firstIndex(where: { $0.localID == localID }) else { return false }
            drafts[currentIndex].serverID = serverPost.id
            drafts[currentIndex].title = serverPost.title
            drafts[currentIndex].originalEditorType = serverPost.contents?.originalContents?.type ?? "markdown"
            drafts[currentIndex].updatedAt = serverPost.modifiedAt ?? Date()
            drafts[currentIndex].isPending = false
            await persist()
            return true
        } catch let error as APIError {
            errorMessage = error.userMessage
            return false
        } catch {
            errorMessage = "That draft could not be saved to LessWrong."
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
        drafts = []
        hasLoaded = false
        errorMessage = nil
        syncWarning = nil
        do {
            try await storage.clearDrafts()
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
            try await storage.saveDrafts(drafts)
        } catch {
            errorMessage = "Draft recovery data could not be written to this device."
        }
    }
}
