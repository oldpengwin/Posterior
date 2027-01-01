import CryptoKit
import Foundation
import PosteriorCore

struct ArchiveOutcome: Sendable {
    let article: OfflineArticle
}

enum OfflineArchiverError: Error, Sendable {
    case alreadyArchived
}

actor OfflineArchiver {
    private static let maxImages = 24
    private static let maxImageBytes = 12 * 1024 * 1024
    private static let maxTotalImageBytes = 48 * 1024 * 1024
    private static let maxPixel = 1_600

    private let storage: ReaderStorage
    private let session: URLSession

    init(storage: ReaderStorage) {
        self.storage = storage
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 25
        configuration.timeoutIntervalForResource = 60
        configuration.httpShouldSetCookies = false
        configuration.httpCookieAcceptPolicy = .never
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.urlCache = nil
        self.session = URLSession(configuration: configuration)
    }

    func archive(
        _ document: ReaderDocument,
        retention: RetentionPeriod,
        now: Date = Date()
    ) async throws -> ArchiveOutcome {
        guard document.archiveID == nil else { throw OfflineArchiverError.alreadyArchived }

        try Task.checkCancellation()
        let content = try HTMLProcessor.sanitizeAndExtract(document.bodyHTML)
        let urls = try HTMLProcessor.imageURLs(in: content.html)
        let images = await downloadImages(urls)

        let rewritten = try HTMLProcessor.rewriteImages(
            in: content.html,
            replacements: images.replacements
        )

        let words = content.plainText.split(whereSeparator: \.isWhitespace).count
        let minutes = max(1, Int(ceil(Double(words) / 238.0)))
        let savedAt = now
        let expiresAt: Date? = document.kind == .post
            ? retention.expiresAt(savedAt: savedAt)
            : nil

        var meta = OfflineArticle(
            id: document.id,
            forum: document.forum,
            title: document.title,
            author: document.author,
            authorURL: document.authorURL,
            sourceURL: document.sourceURL ?? "",
            postedAt: document.postedAt,
            savedAt: savedAt,
            expiresAt: expiresAt,
            wordCount: words,
            readTimeMinutes: minutes,
            scoreText: document.scoreText,
            byteCount: 0,
            imageCount: images.saved.count,
            degradedImageCount: urls.count - images.replacements.count,
            kind: document.kind,
            originalPostID: document.id,
            coverImageName: nil
        )
        meta.byteCount = 0

        let stored = try await storage.writeArticle(
            meta: meta,
            html: rewritten,
            plainText: content.plainText,
            images: images.saved
        )
        return ArchiveOutcome(article: stored)
    }

    private struct ImageBatch {
        let saved: [SavedImage]
        let replacements: [String: String]
    }

    private func downloadImages(_ urls: [URL]) async -> ImageBatch {
        var saved: [SavedImage] = []
        var replacements: [String: String] = [:]
        var downloadedBytes = 0

        for url in urls {
            if Task.isCancelled { break }
            if saved.count >= Self.maxImages || downloadedBytes >= Self.maxTotalImageBytes {
                continue
            }
            guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
                continue
            }

            do {
                var request = URLRequest(url: url)
                request.timeoutInterval = 25
                request.setValue("Posterior/0.1 (iOS; +https://github.com/oldpengwin/Posterior)", forHTTPHeaderField: "User-Agent")
                let (data, response) = try await session.data(for: request)
                guard let http = response as? HTTPURLResponse,
                      http.statusCode == 200,
                      data.count <= Self.maxImageBytes else {
                    continue
                }
                downloadedBytes += data.count
                if downloadedBytes > Self.maxTotalImageBytes { continue }

                let processed = try ImageProcessor.downscale(data, maxPixel: Self.maxPixel)
                let digest = SHA256.hash(data: processed.data)
                let hash = digest.map { String(format: "%02x", $0) }.joined()
                let name = "img-\(hash).\(processed.fileExtension)"
                saved.append(SavedImage(name: name, data: processed.data))
                replacements[url.absoluteString] = "assets/\(name)"
            } catch is CancellationError {
                break
            } catch {
                // The image is omitted from the archive and the caller reports
                // the degraded count. Text and the rest of the post still save.
                continue
            }
        }

        return ImageBatch(saved: saved, replacements: replacements)
    }
}
