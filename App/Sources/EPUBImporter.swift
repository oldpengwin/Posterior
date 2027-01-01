import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif
import ZIPFoundation

struct EPUBImportLimits: Sendable {
    let maxFileBytes: Int
    let maxEntryCount: Int
    let maxEntryBytes: Int
    let maxTotalUncompressedBytes: Int
    let maxXHTMLBytes: Int
    let maxSpineItems: Int
    let maxImageCount: Int
    let maxImageBytes: Int
    let maxTotalImageBytes: Int
    let maxImageReferences: Int
    let maxImageElementsPerChapter: Int
    let maxHTMLElementsPerChapter: Int
    let maxSerializedChapterBytes: Int
    let maxTotalSerializedBytes: Int

    init(
        maxFileBytes: Int = 100 * 1024 * 1024,
        maxEntryCount: Int = 5_000,
        maxEntryBytes: Int = 32 * 1024 * 1024,
        maxTotalUncompressedBytes: Int = 128 * 1024 * 1024,
        maxXHTMLBytes: Int = 4 * 1024 * 1024,
        maxSpineItems: Int = 500,
        maxImageCount: Int = OfflineMediaLimits.maxImages,
        maxImageBytes: Int = OfflineMediaLimits.maxImageBytes,
        maxTotalImageBytes: Int = OfflineMediaLimits.maxTotalImageBytes,
        maxImageReferences: Int = 512,
        maxImageElementsPerChapter: Int = 4_096,
        maxHTMLElementsPerChapter: Int = 100_000,
        maxSerializedChapterBytes: Int = 8 * 1024 * 1024,
        maxTotalSerializedBytes: Int = 64 * 1024 * 1024
    ) {
        self.maxFileBytes = maxFileBytes
        self.maxEntryCount = maxEntryCount
        self.maxEntryBytes = maxEntryBytes
        self.maxTotalUncompressedBytes = maxTotalUncompressedBytes
        self.maxXHTMLBytes = maxXHTMLBytes
        self.maxSpineItems = maxSpineItems
        self.maxImageCount = maxImageCount
        self.maxImageBytes = maxImageBytes
        self.maxTotalImageBytes = maxTotalImageBytes
        self.maxImageReferences = maxImageReferences
        self.maxImageElementsPerChapter = maxImageElementsPerChapter
        self.maxHTMLElementsPerChapter = maxHTMLElementsPerChapter
        self.maxSerializedChapterBytes = maxSerializedChapterBytes
        self.maxTotalSerializedBytes = maxTotalSerializedBytes
    }

    static let standard = EPUBImportLimits()
}

enum EPUBImportError: Error, Equatable, Sendable {
    case unsupportedFileType
    case fileTooLarge(maxBytes: Int)
    case unreadableArchive
    case tooManyEntries(maxCount: Int)
    case entryTooLarge(maxBytes: Int)
    case totalTooLarge(maxBytes: Int)
    case unsafeEntryPath
    case duplicateEntry
    case missingContainer
    case missingPackage
    case malformedPackage
    case encryptedContent
    case fixedLayout
    case tooManyChapters(maxCount: Int)
    case missingContent
    case malformedContent
    case chapterTooLarge(maxBytes: Int)
    case tooManyImageReferences(maxCount: Int)
    case tooManyImageElements(maxCount: Int)
    case tooManyHTMLElements(maxCount: Int)
    case contentTooLarge(maxBytes: Int)
    case noReadableContent

    var userMessage: String {
        switch self {
        case .unsupportedFileType:
            return "Choose an .epub file."
        case .fileTooLarge(let maxBytes):
            return "This EPUB is larger than \(Self.byteText(maxBytes)) and canâ€™t be imported."
        case .unreadableArchive:
            return "This file isnâ€™t a readable EPUB archive."
        case .tooManyEntries(let maxCount):
            return "This EPUB contains more than \(maxCount) files and canâ€™t be imported."
        case .entryTooLarge(let maxBytes):
            return "A file inside this EPUB is larger than \(Self.byteText(maxBytes)) and canâ€™t be imported."
        case .totalTooLarge(let maxBytes):
            return "This EPUB expands to more than \(Self.byteText(maxBytes)) and canâ€™t be imported."
        case .unsafeEntryPath:
            return "This EPUB contains an unsafe file path."
        case .duplicateEntry:
            return "This EPUB contains duplicate file paths."
        case .missingContainer:
            return "This EPUB is missing its META-INF/container.xml file."
        case .missingPackage:
            return "This EPUB is missing its package document."
        case .malformedPackage:
            return "This EPUBâ€™s package metadata is broken."
        case .encryptedContent:
            return "This EPUB is encrypted or DRM-protected. Only DRM-free books can be imported."
        case .fixedLayout:
            return "This EPUB uses a fixed page layout. Only reflowable books can be imported."
        case .tooManyChapters(let maxCount):
            return "This EPUB has more than \(maxCount) chapters and canâ€™t be imported."
        case .missingContent:
            return "This EPUBâ€™s reading order points to a missing chapter."
        case .malformedContent:
            return "A chapter in this EPUB could not be read."
        case .chapterTooLarge(let maxBytes):
            return "A chapter in this EPUB is larger than \(Self.byteText(maxBytes)) and canâ€™t be imported."
        case .tooManyImageReferences(let maxCount):
            return "This EPUB references more than \(maxCount) images and canâ€™t be imported."
        case .tooManyImageElements(let maxCount):
            return "A chapter in this EPUB contains more than \(maxCount) images and canâ€™t be imported."
        case .tooManyHTMLElements(let maxCount):
            return "A chapter in this EPUB contains more than \(maxCount) elements and canâ€™t be imported."
        case .contentTooLarge(let maxBytes):
            return "This EPUBâ€™s text is larger than \(Self.byteText(maxBytes)) after preparation and canâ€™t be imported."
        case .noReadableContent:
            return "This EPUB has no XHTML chapters to read."
        }
    }

    private static func byteText(_ bytes: Int) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }
}

struct EPUBImport: Sendable {
    let document: ReaderDocument
    /// Marker URL in the document body to the original embedded image bytes.
    let images: [String: Data]
}

actor EPUBImporter {
    private static let metadataByteCap = 8 * 1024 * 1024
    private static let rightsMetadataPaths: Set<String> = [
        "META-INF/rights.xml",
        "META-INF/sinf.xml",
    ]
    private static let fontObfuscationAlgorithms: Set<String> = [
        "http://www.idpf.org/2008/embedding",
        "http://ns.adobe.com/pdf/enc#rc",
    ]
    private static let fontMediaTypes: Set<String> = [
        "application/font-sfnt",
        "application/font-woff",
        "application/font-woff2",
        "application/vnd.ms-fontobject",
        "application/vnd.ms-opentype",
        "application/x-font-opentype",
        "application/x-font-otf",
        "application/x-font-truetype",
        "application/x-font-ttf",
        "application/x-font-woff",
        "application/x-font-woff2",
        "font/otf",
        "font/sfnt",
        "font/ttf",
        "font/woff",
        "font/woff2",
    ]

    nonisolated private let limits: EPUBImportLimits

    init(limits: EPUBImportLimits = .standard) {
        self.limits = limits
    }

    func load(from url: URL, forum: Forum = .lessWrong) throws -> EPUBImport {
        #if canImport(Darwin)
        let scopedAccess = url.startAccessingSecurityScopedResource()
        defer {
            if scopedAccess {
                url.stopAccessingSecurityScopedResource()
            }
        }
        #endif

        try Task.checkCancellation()
        try validateSourceFile(url)

        let archive: Archive
        do {
            archive = try Archive(url: url, accessMode: .read)
        } catch {
            throw EPUBImportError.unreadableArchive
        }

        let files = try indexFiles(in: archive)
        let budget = EPUBReadBudget(limit: limits.maxTotalUncompressedBytes)
        try rejectRightsMetadata(files: files)
        try verifyAppleDisplayOptions(archive: archive, files: files, budget: budget)
        let packagePath = try locatePackage(archive: archive, files: files, budget: budget)
        let metadata = try readPackage(
            at: packagePath,
            archive: archive,
            fallbackTitle: fallbackTitle(for: url),
            budget: budget
        )
        try verifyDRMFree(
            archive: archive,
            files: files,
            fontPaths: metadata.fontPaths,
            packagePath: packagePath,
            budget: budget
        )
        return try assemble(
            metadata: metadata,
            archive: archive,
            files: files,
            forum: forum,
            budget: budget
        )
    }

    // MARK: - Source and archive bounds

    private func validateSourceFile(_ url: URL) throws {
        guard url.isFileURL, url.pathExtension.lowercased() == "epub" else {
            throw EPUBImportError.unsupportedFileType
        }

        let values: URLResourceValues
        do {
            values = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        } catch {
            throw EPUBImportError.unreadableArchive
        }
        guard values.isRegularFile == true, let size = values.fileSize else {
            throw EPUBImportError.unreadableArchive
        }
        guard size <= limits.maxFileBytes else {
            throw EPUBImportError.fileTooLarge(maxBytes: limits.maxFileBytes)
        }
    }

    /// Reads only the central directory. No entry is decompressed until every
    /// entry has passed the path, count and size checks.
    private func indexFiles(in archive: Archive) throws -> [String: Entry] {
        var files: [String: Entry] = [:]
        var entryCount = 0
        var totalBytes = 0

        for entry in archive {
            try Task.checkCancellation()
            entryCount += 1
            guard entryCount <= limits.maxEntryCount else {
                throw EPUBImportError.tooManyEntries(maxCount: limits.maxEntryCount)
            }

            try validateEntryPath(entry.path, isDirectory: entry.type == .directory)
            guard entry.type != .symlink else {
                throw EPUBImportError.unsafeEntryPath
            }
            guard let entryBytes = Int(exactly: entry.uncompressedSize) else {
                throw EPUBImportError.entryTooLarge(maxBytes: limits.maxEntryBytes)
            }
            guard entryBytes <= limits.maxEntryBytes else {
                throw EPUBImportError.entryTooLarge(maxBytes: limits.maxEntryBytes)
            }

            let (newTotal, overflow) = totalBytes.addingReportingOverflow(entryBytes)
            guard !overflow, newTotal <= limits.maxTotalUncompressedBytes else {
                throw EPUBImportError.totalTooLarge(maxBytes: limits.maxTotalUncompressedBytes)
            }
            totalBytes = newTotal

            if entry.type == .file {
                guard files[entry.path] == nil else {
                    throw EPUBImportError.duplicateEntry
                }
                files[entry.path] = entry
            }
        }
        return files
    }

    private func validateEntryPath(_ path: String, isDirectory: Bool) throws {
        guard !path.isEmpty,
              !path.hasPrefix("/"),
              !path.hasPrefix("\\"),
              !path.contains("\\"),
              !path.utf8.contains(0) else {
            throw EPUBImportError.unsafeEntryPath
        }

        // A Windows drive path is absolute even though it has no leading slash.
        if let colon = path.firstIndex(of: ":"),
           path.distance(from: path.startIndex, to: colon) == 1 {
            throw EPUBImportError.unsafeEntryPath
        }

        let parts = path.split(separator: "/", omittingEmptySubsequences: false)
        for (index, rawPart) in parts.enumerated() {
            let part = String(rawPart)
            if part.isEmpty {
                guard isDirectory, index == parts.count - 1 else {
                    throw EPUBImportError.unsafeEntryPath
                }
                continue
            }
            if part == "." || part == ".." {
                throw EPUBImportError.unsafeEntryPath
            }
        }
    }

    private var metadataLimit: Int {
        min(limits.maxEntryBytes, Self.metadataByteCap)
    }

    nonisolated private func readEntry(
        _ entry: Entry,
        from archive: Archive,
        maxBytes: Int,
        budget: EPUBReadBudget
    ) throws -> Data {
        guard entry.type == .file else {
            throw EPUBImportError.malformedPackage
        }
        guard maxBytes > 0, entry.uncompressedSize <= UInt64(maxBytes) else {
            throw EPUBImportError.entryTooLarge(maxBytes: maxBytes)
        }

        var data = Data()
        data.reserveCapacity(min(maxBytes, 64 * 1024))
        do {
            let checksum = try archive.extract(
                entry,
                bufferSize: 64 * 1024,
                skipCRC32: false
            ) { chunk in
                guard chunk.count <= maxBytes - data.count else {
                    throw EPUBImportError.entryTooLarge(maxBytes: maxBytes)
                }
                try budget.consume(chunk.count)
                data.append(chunk)
            }
            guard checksum == entry.checksum else {
                throw EPUBImportError.unreadableArchive
            }
        } catch let error as EPUBImportError {
            throw error
        } catch {
            throw EPUBImportError.unreadableArchive
        }
        return data
    }

    // MARK: - DRM and package location

    private func rejectRightsMetadata(files: [String: Entry]) throws {
        if Self.rightsMetadataPaths.contains(where: { files[$0] != nil }) {
            throw EPUBImportError.encryptedContent
        }
    }

    private func verifyAppleDisplayOptions(
        archive: Archive,
        files: [String: Entry],
        budget: EPUBReadBudget
    ) throws {
        let path = "META-INF/com.apple.ibooks.display-options.xml"
        guard let entry = files[path] else { return }
        let data = try readEntry(
            entry,
            from: archive,
            maxBytes: metadataLimit,
            budget: budget
        )
        let document = try parseXML(data)
        for option in document.descendants(named: "option") {
            guard option.attribute("name")?.lowercased() == "fixed-layout" else {
                continue
            }
            let text = metadataText(option).lowercased()
            let value = option.attribute("value")?.lowercased()
            if text == "true" || value == "true" {
                throw EPUBImportError.fixedLayout
            }
        }
    }

    private func verifyDRMFree(
        archive: Archive,
        files: [String: Entry],
        fontPaths: Set<String>,
        packagePath: String,
        budget: EPUBReadBudget
    ) throws {
        try rejectRightsMetadata(files: files)
        guard let entry = files["META-INF/encryption.xml"] else { return }
        let data = try readEntry(entry, from: archive, maxBytes: metadataLimit, budget: budget)

        let document: EPUBXMLNode
        do {
            document = try parseXML(data)
        } catch {
            throw EPUBImportError.encryptedContent
        }

        if !document.descendants(named: "EncryptedKey").isEmpty {
            throw EPUBImportError.encryptedContent
        }
        let encrypted = document.descendants(named: "EncryptedData")
        if encrypted.isEmpty { return }

        for encryptedData in encrypted {
            guard let method = encryptedData.descendants(named: "EncryptionMethod").first,
                  let algorithm = method.attribute("Algorithm")?.lowercased(),
                  Self.fontObfuscationAlgorithms.contains(algorithm) else {
                throw EPUBImportError.encryptedContent
            }
            let references = encryptedData.descendants(named: "CipherReference")
            guard !references.isEmpty else {
                throw EPUBImportError.encryptedContent
            }
            for reference in references {
                guard let uri = reference.attribute("URI"),
                      encryptionTargets(uri: uri, packagePath: packagePath)
                        .contains(where: { fontPaths.contains($0) }) else {
                    // Only manifest-declared fonts may use the font
                    // obfuscation exception. Anything else is DRM.
                    throw EPUBImportError.encryptedContent
                }
            }
        }
    }

    private func encryptionTargets(uri: String, packagePath: String) -> [String] {
        var paths: [String] = []
        if let rootPath = try? normalizeArchivePath(uri, relativeTo: nil) {
            paths.append(rootPath)
        }
        let packageDirectory = directory(of: packagePath)
        if let resolved = try? normalizeArchivePath(uri, relativeTo: packageDirectory),
           !paths.contains(resolved) {
            paths.append(resolved)
        }
        return paths
    }

    private func locatePackage(
        archive: Archive,
        files: [String: Entry],
        budget: EPUBReadBudget
    ) throws -> String {
        guard let entry = files["META-INF/container.xml"] else {
            throw EPUBImportError.missingContainer
        }
        let data = try readEntry(
            entry,
            from: archive,
            maxBytes: metadataLimit,
            budget: budget
        )
        let document = try parseXML(data)
        guard document.name.lowercased() == "container" else {
            throw EPUBImportError.missingPackage
        }

        let rootfiles = document.descendants(named: "rootfile")
        let rootfile = rootfiles.first {
            $0.attribute("media-type")?.lowercased() == "application/oebps-package+xml"
        } ?? rootfiles.first
        guard let rootfile,
              let fullPath = rootfile.attribute("full-path"),
              !fullPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw EPUBImportError.missingPackage
        }

        let packagePath = try normalizeArchivePath(fullPath, relativeTo: nil)
        guard files[packagePath] != nil else {
            throw EPUBImportError.missingPackage
        }
        return packagePath
    }

    // MARK: - OPF

    private func readPackage(
        at packagePath: String,
        archive: Archive,
        fallbackTitle: String,
        budget: EPUBReadBudget
    ) throws -> EPUBPackageMetadata {
        guard let entry = archive[packagePath] else {
            throw EPUBImportError.missingPackage
        }
        // The path came from the validated container, so this lookup is a
        // direct, validated archive read rather than a filesystem extraction.
        let data = try readEntry(
            entry,
            from: archive,
            maxBytes: metadataLimit,
            budget: budget
        )
        let document = try parseXML(data)
        guard document.name.lowercased() == "package" else {
            throw EPUBImportError.malformedPackage
        }

        let metadataNode = document.child(named: "metadata")
        let title = metadataTitle(in: metadataNode, fallback: fallbackTitle)
        let author = metadataAuthor(in: metadataNode)
        if isFixedLayout(metadataNode) {
            throw EPUBImportError.fixedLayout
        }

        guard let manifestNode = document.child(named: "manifest") else {
            throw EPUBImportError.malformedPackage
        }
        let baseDirectory = directory(of: packagePath)
        var manifest: [String: EPUBManifestItem] = [:]
        var fontPaths: Set<String> = []
        for itemNode in manifestNode.children where itemNode.name.lowercased() == "item" {
            guard let id = itemNode.attribute("id"), !id.isEmpty,
                  let href = itemNode.attribute("href"), !href.isEmpty,
                  let mediaType = itemNode.attribute("media-type"), !mediaType.isEmpty,
                  manifest[id] == nil else {
                throw EPUBImportError.malformedPackage
            }
            let properties = itemNode.attribute("properties") ?? ""
            if hasPrePaginatedProperty(properties) {
                throw EPUBImportError.fixedLayout
            }
            let path = try normalizeArchivePath(href, relativeTo: baseDirectory)
            if Self.fontMediaTypes.contains(mediaType.lowercased()) {
                fontPaths.insert(path)
            }
            manifest[id] = EPUBManifestItem(
                path: path,
                mediaType: mediaType
            )
        }

        guard let spineNode = document.child(named: "spine") else {
            throw EPUBImportError.malformedPackage
        }
        var spine: [EPUBSpineItem] = []
        var itemRefCount = 0

        for itemRef in spineNode.children where itemRef.name.lowercased() == "itemref" {
            guard let idref = itemRef.attribute("idref"),
                  let item = manifest[idref] else {
                throw EPUBImportError.malformedPackage
            }
            if hasPrePaginatedProperty(itemRef.attribute("properties")) {
                throw EPUBImportError.fixedLayout
            }

            itemRefCount += 1
            guard itemRefCount <= limits.maxSpineItems else {
                throw EPUBImportError.tooManyChapters(maxCount: limits.maxSpineItems)
            }

            let mediaType = item.mediaType.lowercased()
            guard mediaType == "application/xhtml+xml" || mediaType == "text/html" else {
                continue
            }
            // Only XHTML/HTML documents in the spine are followed. A missing
            // entry is reported when the chapter is read.
            spine.append(EPUBSpineItem(path: item.path))
        }

        guard !spine.isEmpty else {
            throw EPUBImportError.noReadableContent
        }

        return EPUBPackageMetadata(
            title: title,
            author: author,
            spine: spine,
            fontPaths: fontPaths
        )
    }

    private func metadataTitle(in metadata: EPUBXMLNode?, fallback: String) -> String {
        guard let metadata else {
            return normalizedFallbackTitle(fallback)
        }
        let titles = metadata.descendants(named: "title")
            .filter { isDublinCore($0) }
            .map(metadataText)
            .filter { !$0.isEmpty }
        if let first = titles.first {
            return first
        }
        return normalizedFallbackTitle(fallback)
    }

    private func metadataAuthor(in metadata: EPUBXMLNode?) -> String {
        guard let metadata else { return "Unknown author" }
        let creators = metadata.descendants(named: "creator")
            .filter { isDublinCore($0) }
            .filter { !metadataText($0).isEmpty }
        let authored = creators.filter {
            $0.attribute("role")?.lowercased() == "aut"
        }
        let chosen = authored.isEmpty ? creators : authored

        var names: [String] = []
        for creator in chosen {
            let name = metadataText(creator)
            if !names.contains(name) {
                names.append(name)
            }
        }
        guard !names.isEmpty else { return "Unknown author" }
        return String(names.joined(separator: ", ").prefix(512))
    }

    private func isDublinCore(_ node: EPUBXMLNode) -> Bool {
        guard let namespace = node.namespaceURI, !namespace.isEmpty else {
            return true
        }
        return namespace.lowercased().contains("purl.org/dc/elements/1.1")
    }

    private func metadataText(_ node: EPUBXMLNode) -> String {
        let collapsed = node.text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return String(collapsed.prefix(512))
    }

    private func normalizedFallbackTitle(_ fallback: String) -> String {
        let trimmed = fallback.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Untitled EPUB" : String(trimmed.prefix(512))
    }

    private func hasPrePaginatedProperty(_ properties: String?) -> Bool {
        guard let properties else { return false }
        return properties.split(whereSeparator: \.isWhitespace).contains { token in
            let value = token.lowercased()
            return value == "rendition:layout-pre-paginated" || value == "layout-pre-paginated"
        }
    }

    private func isFixedLayout(_ metadata: EPUBXMLNode?) -> Bool {
        guard let metadata else { return false }
        for meta in metadata.descendants(named: "meta") {
            if meta.attribute("property")?.lowercased() == "rendition:layout",
               metadataText(meta).lowercased() == "pre-paginated" {
                return true
            }
            if let name = meta.attribute("name")?.lowercased() {
                let content = meta.attribute("content")?.lowercased() ?? ""
                if name == "fixed-layout", content == "true" {
                    return true
                }
                if name == "rendition:layout", content == "pre-paginated" {
                    return true
                }
            }
        }
        return false
    }

    private func fallbackTitle(for url: URL) -> String {
        url.deletingPathExtension().lastPathComponent
    }

    // MARK: - Chapters and images

    nonisolated private func assemble(
        metadata: EPUBPackageMetadata,
        archive: Archive,
        files: [String: Entry],
        forum: Forum,
        budget: EPUBReadBudget
    ) throws -> EPUBImport {
        var chapters: [String] = []
        var textParts: [String] = []
        var imageState = EPUBImageState()
        var serializedBytes = 0

        for item in metadata.spine {
            try Task.checkCancellation()
            guard let entry = files[item.path] else {
                throw EPUBImportError.missingContent
            }
            guard limits.maxXHTMLBytes > 0,
                  entry.uncompressedSize <= UInt64(limits.maxXHTMLBytes) else {
                throw EPUBImportError.chapterTooLarge(maxBytes: limits.maxXHTMLBytes)
            }
            let data: Data
            do {
                data = try readEntry(
                    entry,
                    from: archive,
                    maxBytes: limits.maxXHTMLBytes,
                    budget: budget
                )
            } catch let error as EPUBImportError {
                if case .entryTooLarge = error {
                    throw EPUBImportError.chapterTooLarge(maxBytes: limits.maxXHTMLBytes)
                }
                throw error
            }
            guard let chapterHTML = decodeText(data) else {
                throw EPUBImportError.malformedContent
            }

            let content: ArticleContent
            do {
                content = try HTMLProcessor.prepareEPUBChapter(
                    chapterHTML,
                    maxImageElements: limits.maxImageElementsPerChapter,
                    maxElements: limits.maxHTMLElementsPerChapter
                ) { source in
                    try self.imageMarker(
                        for: source,
                        chapterPath: item.path,
                        archive: archive,
                        files: files,
                        state: &imageState,
                        budget: budget
                    )
                }
            } catch let error as EPUBImportError {
                throw error
            } catch let error as HTMLProcessorError {
                if case .tooManyImageElements(let maxCount) = error {
                    throw EPUBImportError.tooManyImageElements(maxCount: maxCount)
                }
                if case .tooManyElements(let maxCount) = error {
                    throw EPUBImportError.tooManyHTMLElements(maxCount: maxCount)
                }
                throw EPUBImportError.malformedContent
            } catch {
                throw EPUBImportError.malformedContent
            }

            let safeHTML = content.html.trimmingCharacters(in: .whitespacesAndNewlines)
            let plain = content.plainText.trimmingCharacters(in: .whitespacesAndNewlines)
            let contentBytes = safeHTML.utf8.count + plain.utf8.count
            guard contentBytes <= limits.maxSerializedChapterBytes else {
                throw EPUBImportError.contentTooLarge(maxBytes: limits.maxSerializedChapterBytes)
            }
            let (newSerializedBytes, overflow) = serializedBytes.addingReportingOverflow(contentBytes)
            guard !overflow, newSerializedBytes <= limits.maxTotalSerializedBytes else {
                throw EPUBImportError.contentTooLarge(maxBytes: limits.maxTotalSerializedBytes)
            }
            serializedBytes = newSerializedBytes

            if !safeHTML.isEmpty {
                chapters.append("<section class=\"epub-chapter\">\n\(safeHTML)\n</section>")
            }
            if !plain.isEmpty {
                textParts.append(plain)
            }
        }

        guard !chapters.isEmpty else {
            throw EPUBImportError.noReadableContent
        }

        let document = ReaderDocument(
            id: "epub-\(UUID().uuidString.lowercased())",
            forum: forum,
            title: metadata.title,
            context: "Imported book",
            author: metadata.author,
            authorURL: nil,
            postedAt: nil,
            readTimeMinutes: nil,
            scoreText: nil,
            sourceURL: nil,
            bodyHTML: chapters.joined(separator: "\n"),
            plainText: textParts.joined(separator: "\n\n"),
            kind: .epub,
            archiveID: nil
        )
        return EPUBImport(document: document, images: imageState.images)
    }

    nonisolated private func imageMarker(
        for rawSource: String,
        chapterPath: String,
        archive: Archive,
        files: [String: Entry],
        state: inout EPUBImageState,
        budget: EPUBReadBudget
    ) throws -> String {
        let source = rawSource.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !source.isEmpty, !source.hasPrefix("#") else {
            return try missingMarker(for: "empty|\(source)", state: &state)
        }
        if source.hasPrefix("//") {
            return try missingMarker(for: "external|\(source)", state: &state)
        }
        if let url = URL(string: source), url.scheme != nil {
            // External and synthetic schemes are never loaded for an EPUB.
            return try missingMarker(for: "external|\(source)", state: &state)
        }

        let path = try normalizeArchivePath(
            source,
            relativeTo: directory(of: chapterPath)
        )
        if let existing = state.markerByArchivePath[path] {
            return existing
        }

        let marker = try nextImageMarker(&state)
        state.markerByArchivePath[path] = marker
        guard let entry = files[path] else { return marker }
        guard limits.maxImageBytes > 0, limits.maxImageCount > 0, limits.maxTotalImageBytes > 0 else {
            return marker
        }
        guard entry.uncompressedSize <= UInt64(limits.maxImageBytes) else { return marker }
        guard state.images.count < limits.maxImageCount else { return marker }
        guard let expectedBytes = Int(exactly: entry.uncompressedSize),
              state.storedImageBytes + expectedBytes <= limits.maxTotalImageBytes else {
            return marker
        }

        do {
            let data = try readEntry(
                entry,
                from: archive,
                maxBytes: limits.maxImageBytes,
                budget: budget
            )
            guard !data.isEmpty,
                  state.storedImageBytes + data.count <= limits.maxTotalImageBytes else {
                return marker
            }
            state.images[marker] = data
            state.storedImageBytes += data.count
        } catch let error as EPUBImportError {
            if case .totalTooLarge = error {
                throw error
            }
            // A damaged image is omitted and reported through the degraded
            // image count. The text remains readable.
        } catch {
            // A damaged image is omitted and reported through the degraded
            // image count. The text remains readable.
        }
        return marker
    }

    nonisolated private func nextImageMarker(_ state: inout EPUBImageState) throws -> String {
        guard state.nextIndex < limits.maxImageReferences else {
            throw EPUBImportError.tooManyImageReferences(maxCount: limits.maxImageReferences)
        }
        let marker = HTMLProcessor.importedImageMarker(index: state.nextIndex)
        state.nextIndex += 1
        return marker
    }

    nonisolated private func missingMarker(
        for key: String,
        state: inout EPUBImageState
    ) throws -> String {
        if let existing = state.markerByReference[key] {
            return existing
        }
        let marker = try nextImageMarker(&state)
        state.markerByReference[key] = marker
        return marker
    }

    nonisolated private func decodeText(_ data: Data) -> String? {
        if data.count >= 3,
           data[data.startIndex] == 0xEF,
           data[data.startIndex + 1] == 0xBB,
           data[data.startIndex + 2] == 0xBF {
            if let value = String(data: data.subdata(in: 3..<data.count), encoding: .utf8) {
                return value
            }
        }
        if let value = String(data: data, encoding: .utf8) {
            return value
        }
        return String(data: data, encoding: .utf16)
    }

    // MARK: - Paths

    /// Resolves an archive-relative reference without touching the filesystem.
    /// `relativeTo` is a directory, not a file path.
    nonisolated private func normalizeArchivePath(_ reference: String, relativeTo baseDirectory: String?) throws -> String {
        var value = reference.trimmingCharacters(in: .whitespacesAndNewlines)
        if let end = value.firstIndex(where: { $0 == "#" || $0 == "?" }) {
            value = String(value[..<end])
        }
        guard !value.isEmpty,
              !value.hasPrefix("/"),
              !value.hasPrefix("\\"),
              !value.hasPrefix("//"),
              !value.contains("\\"),
              !value.utf8.contains(0) else {
            throw EPUBImportError.unsafeEntryPath
        }
        if URL(string: value)?.scheme != nil {
            throw EPUBImportError.unsafeEntryPath
        }
        guard let decoded = value.removingPercentEncoding,
              !decoded.isEmpty,
              !decoded.hasPrefix("/"),
              !decoded.hasPrefix("\\"),
              !decoded.contains("\\") else {
            throw EPUBImportError.unsafeEntryPath
        }
        if let colon = decoded.firstIndex(of: ":"),
           decoded.distance(from: decoded.startIndex, to: colon) == 1 {
            throw EPUBImportError.unsafeEntryPath
        }

        var components = baseDirectory?
            .split(separator: "/", omittingEmptySubsequences: true)
            .map(String.init) ?? []
        for rawPart in decoded.split(separator: "/", omittingEmptySubsequences: false) {
            let part = String(rawPart)
            if part.isEmpty {
                throw EPUBImportError.unsafeEntryPath
            }
            if part == "." {
                continue
            }
            if part == ".." {
                guard !components.isEmpty else {
                    throw EPUBImportError.unsafeEntryPath
                }
                components.removeLast()
                continue
            }
            components.append(part)
        }
        guard !components.isEmpty else {
            throw EPUBImportError.unsafeEntryPath
        }
        return components.joined(separator: "/")
    }

    nonisolated private func directory(of path: String) -> String? {
        guard let slash = path.lastIndex(of: "/") else { return nil }
        return String(path[..<slash])
    }

    // MARK: - XML

    private func parseXML(_ data: Data) throws -> EPUBXMLNode {
        let delegate = EPUBXMLParserDelegate()
        let parser = XMLParser(data: data)
        parser.shouldProcessNamespaces = true
        parser.shouldResolveExternalEntities = false
        parser.externalEntityResolvingPolicy = .never
        parser.delegate = delegate
        guard parser.parse(), let root = delegate.root else {
            throw EPUBImportError.malformedPackage
        }
        return root
    }
}

private final class EPUBReadBudget {
    private let limit: Int
    private var used = 0

    init(limit: Int) {
        self.limit = limit
    }

    func consume(_ count: Int) throws {
        let (newUsed, overflow) = used.addingReportingOverflow(count)
        guard !overflow, newUsed <= limit else {
            throw EPUBImportError.totalTooLarge(maxBytes: limit)
        }
        used = newUsed
    }
}

private struct EPUBImageState {
    var nextIndex = 0
    var markerByArchivePath: [String: String] = [:]
    var markerByReference: [String: String] = [:]
    var images: [String: Data] = [:]
    var storedImageBytes = 0
}

private struct EPUBManifestItem {
    let path: String
    let mediaType: String
}

private struct EPUBSpineItem {
    let path: String
}

private struct EPUBPackageMetadata {
    let title: String
    let author: String
    let spine: [EPUBSpineItem]
    let fontPaths: Set<String>
}

private final class EPUBXMLNode {
    let name: String
    let namespaceURI: String?
    let attributes: [String: String]
    var children: [EPUBXMLNode] = []
    var text = ""

    init(name: String, namespaceURI: String?, attributes: [String: String]) {
        self.name = name
        self.namespaceURI = namespaceURI
        self.attributes = attributes
    }

    func attribute(_ name: String) -> String? {
        if let exact = attributes[name] {
            return exact
        }
        return attributes.first {
            $0.key.caseInsensitiveCompare(name) == .orderedSame
        }?.value
    }

    func child(named name: String) -> EPUBXMLNode? {
        children.first {
            $0.name.caseInsensitiveCompare(name) == .orderedSame
        }
    }

    func descendants(named name: String) -> [EPUBXMLNode] {
        var result: [EPUBXMLNode] = []
        for child in children {
            if child.name.caseInsensitiveCompare(name) == .orderedSame {
                result.append(child)
            }
            result.append(contentsOf: child.descendants(named: name))
        }
        return result
    }
}

private final class EPUBXMLParserDelegate: NSObject, XMLParserDelegate {
    private var stack: [EPUBXMLNode] = []
    private(set) var root: EPUBXMLNode?

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        let node = EPUBXMLNode(
            name: localXMLName(elementName),
            namespaceURI: namespaceURI,
            attributes: normalizedAttributes(attributeDict)
        )
        if let parent = stack.last {
            parent.children.append(node)
        } else if root == nil {
            root = node
        }
        stack.append(node)
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        stack.last?.text += string
    }

    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
        guard let value = String(data: CDATABlock, encoding: .utf8) else { return }
        stack.last?.text += value
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        if !stack.isEmpty {
            stack.removeLast()
        }
    }

    private func normalizedAttributes(_ attributes: [String: String]) -> [String: String] {
        var result: [String: String] = [:]
        for (key, value) in attributes {
            result[localXMLName(key)] = value
        }
        return result
    }
}

private func localXMLName(_ name: String) -> String {
    guard let colon = name.lastIndex(of: ":") else { return name }
    return String(name[name.index(after: colon)...])
}
