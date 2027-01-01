import Foundation
import Observation
import PosteriorCore

@MainActor
@Observable
final class LibraryStore {
    let storage: ReaderStorage

    var articles: [OfflineArticle] = []
    var isLoaded = false
    var isLoading = false
    var errorMessage: String?
    var saveWarning: String?
    var notificationsDenied = false

    private let archiver: OfflineArchiver
    private let notifications: ReaderNotifications

    init(storage: ReaderStorage, notifications: ReaderNotifications = ReaderNotifications()) {
        self.storage = storage
        self.archiver = OfflineArchiver(storage: storage)
        self.notifications = notifications
    }

    func article(for id: String) -> OfflineArticle? {
        articles.first { $0.id == id }
    }

    func isSaved(_ id: String) -> Bool {
        article(for: id) != nil
    }

    func load() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            articles = try await storage.listArticles()
            isLoaded = true
            await pruneExpired()
        } catch {
            errorMessage = message(for: error)
        }
    }

    @discardableResult
    func save(
        document: ReaderDocument,
        retention: RetentionPeriod,
        now: Date = Date()
    ) async -> Bool {
        if article(for: document.id) != nil {
            return await renew(id: document.id, retention: retention, now: now)
        }

        saveWarning = nil
        errorMessage = nil

        let authorized = await notifications.requestAuthorization()
        notificationsDenied = !authorized

        do {
            let outcome = try await archiver.archive(document, retention: retention, now: now)
            articles.removeAll { $0.id == outcome.article.id }
            articles.append(outcome.article)
            sortArticles()

            var warnings: [String] = []
            if outcome.article.degradedImageCount > 0 {
                let count = outcome.article.degradedImageCount
                warnings.append(count == 1 ? "1 image could not be stored offline." : "\(count) images could not be stored offline.")
            }

            if authorized {
                do {
                    try await notifications.schedule(for: outcome.article)
                } catch {
                    notificationsDenied = true
                    warnings.append("The countdown reminders could not be scheduled.")
                }
            } else {
                warnings.append("Notifications are off, so countdown reminders will not appear.")
            }

            if !warnings.isEmpty {
                saveWarning = warnings.joined(separator: " ")
            }
            return true
        } catch {
            errorMessage = message(for: error)
            return false
        }
    }

    @discardableResult
    func renew(id: String, retention: RetentionPeriod, now: Date = Date()) async -> Bool {
        saveWarning = nil
        errorMessage = nil
        do {
            let updated = try await storage.renewArticle(id: id, retention: retention, now: now)
            if let index = articles.firstIndex(where: { $0.id == id }) {
                articles[index] = updated
            } else {
                articles.append(updated)
            }
            sortArticles()

            guard updated.expiresAt != nil else { return true }
            let authorized = await notifications.requestAuthorization()
            notificationsDenied = !authorized
            if authorized {
                do {
                    try await notifications.schedule(for: updated)
                } catch {
                    notificationsDenied = true
                    saveWarning = "The countdown reminders could not be scheduled."
                }
            } else {
                saveWarning = "Notifications are off, so countdown reminders will not appear."
            }
            return true
        } catch {
            errorMessage = message(for: error)
            return false
        }
    }

    @discardableResult
    func remove(id: String) async -> Bool {
        saveWarning = nil
        errorMessage = nil
        do {
            try await storage.removeArticle(id: id)
            articles.removeAll { $0.id == id }
            await notifications.cancel(for: id)
            return true
        } catch ReaderStorageError.articleNotFound {
            articles.removeAll { $0.id == id }
            await notifications.cancel(for: id)
            return true
        } catch {
            errorMessage = message(for: error)
            return false
        }
    }

    func pruneExpired(now: Date = Date()) async {
        let expired = articles.filter { $0.isExpired(now: now) }
        guard !expired.isEmpty else { return }
        for article in expired {
            do {
                try await storage.removeArticle(id: article.id)
                await notifications.cancel(for: article.id)
                articles.removeAll { $0.id == article.id }
            } catch ReaderStorageError.articleNotFound {
                articles.removeAll { $0.id == article.id }
            } catch {
                errorMessage = message(for: error)
            }
        }
        sortArticles()
    }

    func document(for article: OfflineArticle) async throws -> ReaderDocument {
        let stored = try await storage.readArticle(id: article.id)
        let meta = stored.meta
        return ReaderDocument(
            id: meta.id,
            forum: meta.sourceForum,
            title: meta.title,
            context: meta.kind == .epub ? "Imported book" : nil,
            author: meta.author,
            authorURL: meta.authorURL,
            postedAt: meta.postedAt,
            readTimeMinutes: meta.readTimeMinutes,
            scoreText: meta.scoreText,
            sourceURL: meta.sourceURL.isEmpty ? nil : meta.sourceURL,
            bodyHTML: stored.html,
            plainText: stored.plainText,
            kind: meta.kind,
            archiveID: meta.id
        )
    }

    private func sortArticles() {
        articles.sort { $0.savedAt > $1.savedAt }
    }

    private func message(for error: Error) -> String {
        if let error = error as? ReaderStorageError {
            return error.userMessage
        }
        if error is OfflineArchiverError {
            return "That article is already saved."
        }
        if error is ReaderCompressionError {
            return "The article could not be compressed."
        }
        if error is HTMLProcessorError {
            return "The article could not be prepared for offline reading."
        }
        return "The offline library could not be updated."
    }
}
