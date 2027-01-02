import Foundation
import PosteriorCore

enum ReaderStorageError: Error, Sendable {
    case missingReaderAssets
    case unsafeIdentifier
    case articleAlreadyExists
    case articleNotFound
    case corruptArticle(String)
    case unsafePagePath

    var userMessage: String {
        switch self {
        case .missingReaderAssets:
            return "The reader resources are missing from this build."
        case .unsafeIdentifier:
            return "That article identifier is not valid."
        case .articleAlreadyExists:
            return "That article is already saved."
        case .articleNotFound:
            return "That offline copy is no longer on this device."
        case .corruptArticle:
            return "An offline copy could not be read."
        case .unsafePagePath:
            return "That temporary reader page path is not valid."
        }
    }
}

struct SavedImage: Sendable {
    let name: String
    let data: Data
}

struct StoredArticle: Sendable {
    let meta: OfflineArticle
    let html: String
    let plainText: String
}

actor ReaderStorage {
    nonisolated let supportRoot: URL
    nonisolated let readerRoot: URL

    private let fileManager = FileManager.default

    init(rootDirectory: URL? = nil) {
        let fileManager = FileManager.default
        let base: URL
        if let rootDirectory {
            base = rootDirectory
        } else {
            base = fileManager.urls(
                for: .applicationSupportDirectory,
                in: .userDomainMask
            )[0].appendingPathComponent("Posterior", isDirectory: true)
        }
        self.supportRoot = base
        self.readerRoot = base.appendingPathComponent("Reader", isDirectory: true)
    }

    private var assetsRoot: URL { readerRoot.appendingPathComponent("Assets", isDirectory: true) }
    private var offlineRoot: URL { readerRoot.appendingPathComponent("Offline", isDirectory: true) }
    private var pagesRoot: URL { readerRoot.appendingPathComponent("Pages", isDirectory: true) }
    private var stagingRoot: URL { readerRoot.appendingPathComponent("Staging", isDirectory: true) }
    private var cacheRoot: URL { supportRoot.appendingPathComponent("Cache", isDirectory: true) }
    private var draftsRoot: URL { supportRoot.appendingPathComponent("Drafts", isDirectory: true) }

    /// Directories whose meta.json failed to decode on the last listing. They
    /// are skipped so one bad copy cannot hide the whole library; the names
    /// are validated directory identifiers and can be removed individually.
    private(set) var corruptArticleIDs: [String] = []

    func prepare() throws {
        #if DEBUG
        OpenLog.stage("storage.prepare.start")
        #endif
        for directory in [supportRoot, readerRoot, assetsRoot, offlineRoot, pagesRoot, stagingRoot, cacheRoot, draftsRoot] {
            try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        try installReaderAssets()
        try cleanupTransientFiles()
        #if DEBUG
        OpenLog.stage("storage.prepare.end")
        #endif
    }

    // MARK: - Reader assets

    private func installReaderAssets() throws {
        #if DEBUG
        OpenLog.stage("storage.install.start")
        #endif
        let version = [
            Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "",
            Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "",
        ].joined(separator: ".")
        let marker = assetsRoot.appendingPathComponent(".version")
        let installed = (try? String(contentsOf: marker, encoding: .utf8)) ?? ""
        let entry = assetsRoot.appendingPathComponent("reader.css")
        if installed == version, fileManager.fileExists(atPath: entry.path) {
            #if DEBUG
            OpenLog.stage("storage.install.skipped")
            #endif
            return
        }

        #if DEBUG
        OpenLog.stage("storage.install.copy.begin")
        #endif
        guard let source = Bundle.main.url(forResource: "Reader", withExtension: nil) else {
            throw ReaderStorageError.missingReaderAssets
        }
        if fileManager.fileExists(atPath: assetsRoot.path) {
            try fileManager.removeItem(at: assetsRoot)
        }
        try fileManager.copyItem(at: source, to: assetsRoot)

        let fonts = assetsRoot.appendingPathComponent("fonts", isDirectory: true)
        try fileManager.createDirectory(at: fonts, withIntermediateDirectories: true)
        for name in [
            "ETBook-Roman.ttf",
            "ETBook-Bold.ttf",
            "OpenDyslexic-Regular.otf",
            "OpenDyslexic-Bold.otf",
            "OpenDyslexic-Italic.otf",
            "OpenDyslexic-BoldItalic.otf",
        ] {
            guard let font = Bundle.main.url(forResource: name, withExtension: nil) else {
                throw ReaderStorageError.missingReaderAssets
            }
            try fileManager.copyItem(at: font, to: fonts.appendingPathComponent(name))
        }

        try Data(version.utf8).write(to: marker, options: .atomic)
        #if DEBUG
        OpenLog.stage("storage.install.copy.end")
        #endif
    }

    // MARK: - Bookkeeping

    func listArticles() throws -> [OfflineArticle] {
        let urls = try fileManager.contentsOfDirectory(
            at: offlineRoot,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: []
        )
        var articles: [OfflineArticle] = []
        var corrupt: [String] = []
        for url in urls {
            let name = url.lastPathComponent
            if name.hasPrefix(".") { continue }
            let isDirectory = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            guard isDirectory else { continue }
            let metaURL = url.appendingPathComponent("meta.json")
            guard fileManager.fileExists(atPath: metaURL.path) else { continue }
            do {
                let data = try Data(contentsOf: metaURL)
                articles.append(try JSONDecoder().decode(OfflineArticle.self, from: data))
            } catch {
                // One corrupt copy must not make every offline article vanish.
                // Keep its validated directory name for an explicit removal.
                corrupt.append(name)
            }
        }
        corruptArticleIDs = corrupt
        return articles.sorted { $0.savedAt > $1.savedAt }
    }

    func writeArticle(
        meta: OfflineArticle,
        html: String,
        plainText: String,
        images: [SavedImage]
    ) throws -> OfflineArticle {
        try validateIdentifier(meta.id)
        let finalDirectory = offlineRoot.appendingPathComponent(meta.id, isDirectory: true)
        guard !fileManager.fileExists(atPath: finalDirectory.path) else {
            throw ReaderStorageError.articleAlreadyExists
        }

        let staging = stagingRoot.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fileManager.createDirectory(at: staging, withIntermediateDirectories: true)
        let assets = staging.appendingPathComponent("assets", isDirectory: true)
        try fileManager.createDirectory(at: assets, withIntermediateDirectories: true)

        do {
            let bodyData = try ReaderCompression.compressString(html)
            let textData = try ReaderCompression.compressString(plainText)
            try bodyData.write(to: staging.appendingPathComponent("body.html.lzma"), options: .atomic)
            try textData.write(to: staging.appendingPathComponent("text.txt.lzma"), options: .atomic)

            var imageBytes = 0
            for image in images {
                try validateImageName(image.name)
                try image.data.write(to: assets.appendingPathComponent(image.name), options: .atomic)
                imageBytes += image.data.count
            }

            var completed = meta
            completed.byteCount = Int64(bodyData.count + textData.count + imageBytes)
            completed.imageCount = images.count
            let metaData = try JSONEncoder().encode(completed)
            try metaData.write(to: staging.appendingPathComponent("meta.json"), options: .atomic)

            try fileManager.moveItem(at: staging, to: finalDirectory)
            return completed
        } catch {
            try? fileManager.removeItem(at: staging)
            throw error
        }
    }

    func readArticle(id: String) throws -> StoredArticle {
        try validateIdentifier(id)
        let directory = offlineRoot.appendingPathComponent(id, isDirectory: true)
        let metaURL = directory.appendingPathComponent("meta.json")
        guard fileManager.fileExists(atPath: metaURL.path) else {
            throw ReaderStorageError.articleNotFound
        }
        let meta = try JSONDecoder().decode(OfflineArticle.self, from: Data(contentsOf: metaURL))
        let body = try Data(contentsOf: directory.appendingPathComponent("body.html.lzma"))
        let text = try Data(contentsOf: directory.appendingPathComponent("text.txt.lzma"))
        return StoredArticle(
            meta: meta,
            html: try ReaderCompression.decompressString(body),
            plainText: try ReaderCompression.decompressString(text)
        )
    }

    func renewArticle(id: String, retention: RetentionPeriod, now: Date = Date()) throws -> OfflineArticle {
        try validateIdentifier(id)
        let directory = offlineRoot.appendingPathComponent(id, isDirectory: true)
        let metaURL = directory.appendingPathComponent("meta.json")
        guard fileManager.fileExists(atPath: metaURL.path) else {
            throw ReaderStorageError.articleNotFound
        }
        var meta = try JSONDecoder().decode(OfflineArticle.self, from: Data(contentsOf: metaURL))
        guard meta.expiresAt != nil else { return meta }
        meta.savedAt = now
        meta.expiresAt = retention.expiresAt(savedAt: now)
        try JSONEncoder().encode(meta).write(to: metaURL, options: .atomic)
        return meta
    }

    func removeArticle(id: String) throws {
        try validateIdentifier(id)
        let directory = offlineRoot.appendingPathComponent(id, isDirectory: true)
        guard fileManager.fileExists(atPath: directory.path) else {
            throw ReaderStorageError.articleNotFound
        }
        try fileManager.removeItem(at: directory)
    }

    // MARK: - Pages

    func materializePage(
        for document: ReaderDocument,
        readerFontSize: Double = 19,
        vote: PostVoteState? = nil,
        includeVoting: Bool = false,
        voterSignedIn: Bool = false
    ) throws -> URL {
        guard fileManager.fileExists(atPath: assetsRoot.appendingPathComponent("reader.css").path) else {
            throw ReaderStorageError.missingReaderAssets
        }

        let pageDirectory: URL
        if let archiveID = document.archiveID {
            try validateIdentifier(archiveID)
            pageDirectory = offlineRoot.appendingPathComponent(archiveID, isDirectory: true)
            guard fileManager.fileExists(atPath: pageDirectory.appendingPathComponent("meta.json").path) else {
                throw ReaderStorageError.articleNotFound
            }
        } else {
            pageDirectory = pagesRoot.appendingPathComponent(UUID().uuidString, isDirectory: true)
            try fileManager.createDirectory(at: pageDirectory, withIntermediateDirectories: true)
        }

        let page = pageDirectory.appendingPathComponent("index.html")
        let html = ReaderTemplate.document(
            for: document,
            readerFontSize: readerFontSize,
            vote: vote,
            includeVoting: includeVoting,
            voterSignedIn: voterSignedIn
        )
        try Data(html.utf8).write(to: page, options: .atomic)
        return page
    }

    func removePage(at pageURL: URL) throws {
        let page = pageURL.standardizedFileURL
        let pagesPrefix = pagesRoot.standardizedFileURL.path + "/"
        let offlinePrefix = offlineRoot.standardizedFileURL.path + "/"

        if page.path.hasPrefix(pagesPrefix) {
            let directory = page.deletingLastPathComponent()
            if fileManager.fileExists(atPath: directory.path) {
                try fileManager.removeItem(at: directory)
            }
        } else if page.path.hasPrefix(offlinePrefix) {
            if fileManager.fileExists(atPath: page.path) {
                try fileManager.removeItem(at: page)
            }
        } else {
            throw ReaderStorageError.unsafePagePath
        }
    }

    // MARK: - Draft recovery

    private func draftsURL(for forum: Forum) -> URL {
        if forum == .lessWrong {
            return draftsRoot.appendingPathComponent("drafts.json")
        }
        return draftsRoot.appendingPathComponent("drafts-\(forum.rawValue).json")
    }

    func loadDrafts(for forum: Forum) throws -> [DraftRecord] {
        let url = draftsURL(for: forum)
        guard fileManager.fileExists(atPath: url.path) else { return [] }
        return try JSONDecoder().decode([DraftRecord].self, from: Data(contentsOf: url))
    }

    func saveDrafts(_ drafts: [DraftRecord], for forum: Forum) throws {
        let data = try JSONEncoder().encode(drafts)
        try data.write(to: draftsURL(for: forum), options: .atomic)
    }

    func clearDrafts(for forum: Forum) throws {
        let url = draftsURL(for: forum)
        if fileManager.fileExists(atPath: url.path) {
            try fileManager.removeItem(at: url)
        }
    }

    // MARK: - Feed cache

    func saveFeedCache(mode: String, forum: Forum, posts: [LWPost]) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(posts)
        let compressed = try ReaderCompression.compress(data)
        try compressed.write(
            to: cacheRoot.appendingPathComponent("feed-\(forum.rawValue)-\(mode).lzma"),
            options: .atomic
        )
    }

    func loadFeedCache(mode: String, forum: Forum) throws -> [LWPost]? {
        let url = cacheRoot.appendingPathComponent("feed-\(forum.rawValue)-\(mode).lzma")
        guard fileManager.fileExists(atPath: url.path) else { return nil }
        let compressed = try Data(contentsOf: url)
        let data = try ReaderCompression.decompress(compressed)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let value = try container.decode(String.self)
            guard let date = APIDate.parse(value) else {
                throw DecodingError.dataCorruptedError(in: container, debugDescription: "Invalid cached date")
            }
            return date
        }
        return try decoder.decode([LWPost].self, from: data)
    }

    // MARK: - Cleanup

    private func cleanupTransientFiles() throws {
        let pages = try fileManager.contentsOfDirectory(
            at: pagesRoot,
            includingPropertiesForKeys: nil
        )
        for page in pages {
            try fileManager.removeItem(at: page)
        }
        let staging = try fileManager.contentsOfDirectory(
            at: stagingRoot,
            includingPropertiesForKeys: nil
        )
        for entry in staging {
            try fileManager.removeItem(at: entry)
        }
        let offline = try fileManager.contentsOfDirectory(
            at: offlineRoot,
            includingPropertiesForKeys: nil
        )
        for entry in offline {
            let page = entry.appendingPathComponent("index.html")
            if fileManager.fileExists(atPath: page.path) {
                try fileManager.removeItem(at: page)
            }
        }
    }

    private func validateIdentifier(_ identifier: String) throws {
        guard !identifier.isEmpty else { throw ReaderStorageError.unsafeIdentifier }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        if identifier.unicodeScalars.contains(where: { !allowed.contains($0) }) {
            throw ReaderStorageError.unsafeIdentifier
        }
    }

    private func validateImageName(_ name: String) throws {
        guard !name.isEmpty, !name.hasPrefix("."), !name.contains("/"), !name.contains("\\") else {
            throw ReaderStorageError.unsafeIdentifier
        }
    }
}
