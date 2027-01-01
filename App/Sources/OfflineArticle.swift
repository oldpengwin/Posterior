import Foundation
import PosteriorCore

enum OfflineContentKind: String, Codable, Sendable {
    case post
    case epub
}

struct OfflineArticle: Codable, Identifiable, Hashable, Sendable {
    let id: String
    var forum: Forum?
    var title: String
    var author: String
    var authorURL: String?
    var sourceURL: String
    var postedAt: Date?
    var savedAt: Date
    var expiresAt: Date?
    var wordCount: Int
    var readTimeMinutes: Int?
    var scoreText: String?
    var byteCount: Int64
    var imageCount: Int
    var degradedImageCount: Int
    var kind: OfflineContentKind
    var originalPostID: String?
    var coverImageName: String?

    var sourceForum: Forum {
        forum ?? .lessWrong
    }

    var sourceLabel: String {
        kind == .epub ? "EPUB" : sourceForum.title
    }

    var isPermanent: Bool {
        expiresAt == nil
    }

    var retention: RetentionPeriod? {
        OfflineWindow.retention(savedAt: savedAt, expiresAt: expiresAt)
    }

    func isExpired(now: Date = Date()) -> Bool {
        guard let expiresAt else { return false }
        return now >= expiresAt
    }

    func remaining(now: Date = Date()) -> TimeInterval {
        guard let expiresAt else { return .infinity }
        return max(0, expiresAt.timeIntervalSince(now))
    }

    func daysLeft(now: Date = Date()) -> Int? {
        guard let expiresAt else { return nil }
        let seconds = max(0, expiresAt.timeIntervalSince(now))
        return Int(ceil(seconds / 86_400))
    }

    var sizeText: String {
        ByteCountFormatter.string(fromByteCount: byteCount, countStyle: .file)
    }
}

struct ReaderDocument: Sendable, Equatable {
    let id: String
    let forum: Forum
    let title: String
    let context: String?
    let author: String
    let authorURL: String?
    let postedAt: Date?
    let readTimeMinutes: Int?
    let scoreText: String?
    let sourceURL: String?
    let bodyHTML: String
    let plainText: String
    let kind: OfflineContentKind
    let archiveID: String?

    static func post(
        _ post: LWPost,
        content: ArticleContent,
        forum: Forum,
        archiveID: String? = nil
    ) -> ReaderDocument {
        let primary = post.primaryAuthor
        return ReaderDocument(
            id: post.id,
            forum: forum,
            title: post.title,
            context: nil,
            author: primary?.name ?? post.authorNames.first ?? "Forum",
            authorURL: primary?.pageUrl,
            postedAt: post.postedAt,
            readTimeMinutes: post.readTimeMinutesValue,
            scoreText: post.scoreText,
            sourceURL: post.url?.absoluteString,
            bodyHTML: content.html,
            plainText: content.plainText,
            kind: .post,
            archiveID: archiveID
        )
    }
}
