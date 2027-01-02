import CryptoKit
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import PosteriorCore

struct ArchiveOutcome: Sendable {
    let article: OfflineArticle
}

enum OfflineArchiverError: Error, Sendable {
    case alreadyArchived
    case unsupportedDocument
}

private enum ImageDownloadError: Error {
    case badStatus
    case tooLarge
}

/// Shared image policy for post downloads and EPUB imports.
enum OfflineMediaLimits {
    static let maxImages = 24
    static let maxImageBytes = 12 * 1024 * 1024
    static let maxTotalImageBytes = 48 * 1024 * 1024
    static let maxPixel = 1_600
}

actor OfflineArchiver {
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
        guard document.kind == .post else { throw OfflineArchiverError.unsupportedDocument }

        try Task.checkCancellation()
        let baseURL = document.forum.baseURL
        let content = try HTMLProcessor.sanitizeAndExtract(document.bodyHTML, baseURL: baseURL)
        let urls = try HTMLProcessor.imageURLs(in: content.html, baseURL: baseURL)
        let images = await downloadImages(urls)

        let rewritten = try HTMLProcessor.rewriteImages(
            in: content.html,
            replacements: images.replacements,
            baseURL: baseURL
        )
        return try await persist(
            document: document,
            content: content,
            rewrittenHTML: rewritten,
            images: images.saved,
            degradedImageCount: max(0, urls.count - images.replacements.count),
            retention: retention,
            now: now
        )
    }

    /// Books never use the network. Their images were read from the EPUB and
    /// are written through the same archive path as downloaded post images.
    func archive(imported book: EPUBImport, now: Date = Date()) async throws -> ArchiveOutcome {
        guard book.document.archiveID == nil else { throw OfflineArchiverError.alreadyArchived }
        guard book.document.kind == .epub else { throw OfflineArchiverError.unsupportedDocument }

        try Task.checkCancellation()
        let content = ArticleContent(
            html: book.document.bodyHTML,
            plainText: book.document.plainText
        )
        let baseURL = book.document.forum.baseURL
        let urls = try HTMLProcessor.imageURLs(in: content.html, baseURL: baseURL)
        let images = processEmbeddedImages(book.images)
        let rewritten = try HTMLProcessor.rewriteImages(
            in: content.html,
            replacements: images.replacements,
            baseURL: baseURL
        )
        return try await persist(
            document: book.document,
            content: content,
            rewrittenHTML: rewritten,
            images: images.saved,
            degradedImageCount: max(0, urls.count - images.replacements.count),
            retention: nil,
            now: now
        )
    }

    private func persist(
        document: ReaderDocument,
        content: ArticleContent,
        rewrittenHTML: String,
        images: [SavedImage],
        degradedImageCount: Int,
        retention: RetentionPeriod?,
        now: Date
    ) async throws -> ArchiveOutcome {
        let words = content.plainText.split(whereSeparator: \.isWhitespace).count
        let minutes = max(1, Int(ceil(Double(words) / 238.0)))

        let expiresAt: Date?
        if document.kind == .post {
            guard let retention else {
                throw OfflineArchiverError.unsupportedDocument
            }
            expiresAt = retention.expiresAt(savedAt: now)
        } else {
            expiresAt = nil
        }

        let meta = OfflineArticle(
            id: document.id,
            forum: document.forum,
            title: document.title,
            author: document.author,
            authorURL: document.authorURL,
            sourceURL: document.sourceURL ?? "",
            postedAt: document.postedAt,
            savedAt: now,
            expiresAt: expiresAt,
            wordCount: words,
            readTimeMinutes: minutes,
            scoreText: document.scoreText,
            byteCount: 0,
            imageCount: images.count,
            degradedImageCount: max(0, degradedImageCount),
            kind: document.kind,
            originalPostID: document.id,
            coverImageName: nil
        )

        let stored = try await storage.writeArticle(
            meta: meta,
            html: rewrittenHTML,
            plainText: content.plainText,
            images: images
        )
        return ArchiveOutcome(article: stored)
    }

    private struct ImageBatch {
        let saved: [SavedImage]
        let replacements: [String: String]
    }

    private func downloadImages(_ urls: [URL]) async -> ImageBatch {
        var saved: [SavedImage] = []
        var savedNames: Set<String> = []
        var replacements: [String: String] = [:]
        var downloadedBytes = 0

        for url in urls {
            if Task.isCancelled { break }
            if saved.count >= OfflineMediaLimits.maxImages
                || downloadedBytes >= OfflineMediaLimits.maxTotalImageBytes {
                continue
            }
            guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
                continue
            }

            do {
                let remaining = OfflineMediaLimits.maxTotalImageBytes - downloadedBytes
                let limit = min(OfflineMediaLimits.maxImageBytes, remaining)
                guard limit > 0 else { continue }
                let data = try await downloadImageData(url, limit: limit)
                downloadedBytes += data.count

                let image = try makeSavedImage(from: data)
                if savedNames.insert(image.name).inserted {
                    saved.append(image)
                }
                replacements[url.absoluteString] = "assets/\(image.name)"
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

    private func downloadImageData(_ url: URL, limit: Int) async throws -> Data {
        var request = URLRequest(url: url)
        request.timeoutInterval = 25
        request.setValue(AppUserAgent.value, forHTTPHeaderField: "User-Agent")
        let (bytes, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw ImageDownloadError.badStatus
        }
        if http.expectedContentLength > Int64(limit) {
            throw ImageDownloadError.tooLarge
        }
        var data = Data()
        if http.expectedContentLength > 0 {
            data.reserveCapacity(Int(min(http.expectedContentLength, Int64(limit))))
        }
        // Enforce the image cap while streaming; never buffer an unbounded body
        // before rejecting it.
        for try await byte in bytes {
            guard data.count < limit else { throw ImageDownloadError.tooLarge }
            data.append(byte)
        }
        return data
    }

    private func processEmbeddedImages(_ images: [String: Data]) -> ImageBatch {
        var saved: [SavedImage] = []
        var savedNames: Set<String> = []
        var replacements: [String: String] = [:]
        var savedBytes = 0

        for (reference, data) in images.sorted(by: { $0.key < $1.key }) {
            if Task.isCancelled { break }
            guard saved.count < OfflineMediaLimits.maxImages,
                  data.count <= OfflineMediaLimits.maxImageBytes,
                  data.count <= OfflineMediaLimits.maxTotalImageBytes - savedBytes else {
                continue
            }

            do {
                let image = try makeSavedImage(from: data)
                if savedNames.insert(image.name).inserted {
                    savedBytes += data.count
                    saved.append(image)
                }
                replacements[reference] = "assets/\(image.name)"
            } catch {
                // The marker then becomes the visible unavailable-image text
                // and the degraded count reports the omission.
                continue
            }
        }
        return ImageBatch(saved: saved, replacements: replacements)
    }

    private func makeSavedImage(from data: Data) throws -> SavedImage {
        let processed = try ImageProcessor.downscale(
            data,
            maxPixel: OfflineMediaLimits.maxPixel
        )
        let digest = SHA256.hash(data: processed.data)
        let hash = digest.map { String(format: "%02x", $0) }.joined()
        return SavedImage(
            name: "img-\(hash).\(processed.fileExtension)",
            data: processed.data
        )
    }
}
