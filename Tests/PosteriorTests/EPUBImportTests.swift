import XCTest
import ZIPFoundation
@testable import Posterior

final class EPUBImportTests: XCTestCase {
    private static let coverPNG = Data(
        base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII="
    )!

    private static let containerXML = """
    <?xml version="1.0" encoding="UTF-8"?>
    <container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
      <rootfiles>
        <rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/>
      </rootfiles>
    </container>
    """

    private static let packageXML = """
    <?xml version="1.0" encoding="UTF-8"?>
    <package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="book-id">
      <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
        <dc:identifier id="book-id">urn:uuid:posterior-test-book</dc:identifier>
        <dc:title>A Tiny Book</dc:title>
        <dc:creator>Ada Lovelace</dc:creator>
        <dc:language>en</dc:language>
        <meta property="dcterms:modified">2027-01-01T00:00:00Z</meta>
      </metadata>
      <manifest>
        <item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>
        <item id="chapter-one" href="Text/chapter1.xhtml" media-type="application/xhtml+xml"/>
        <item id="chapter-two" href="Text/chapter2.xhtml" media-type="application/xhtml+xml"/>
        <item id="extra" href="Text/extra.xhtml" media-type="application/xhtml+xml"/>
        <item id="styles" href="Styles/book.css" media-type="text/css"/>
        <item id="cover" href="Images/cover.png" media-type="image/png"/>
      </manifest>
      <spine>
        <itemref idref="chapter-one"/>
        <itemref idref="chapter-two"/>
      </spine>
    </package>
    """

    private static let chapterOne = """
    <?xml version="1.0" encoding="UTF-8"?>
    <html xmlns="http://www.w3.org/1999/xhtml">
    <head>
      <title>Chapter One</title>
      <link rel="stylesheet" type="text/css" href="../Styles/book.css"/>
      <style type="text/css">p { color: red; }</style>
      <script>window.evil = true;</script>
    </head>
    <body onload="evil()">
      <h2>Chapter One</h2>
      <p onclick="evil()">First chapter text.</p>
      <iframe src="https://example.com/frame"></iframe>
      <p><img src="../Images/cover.png" alt="Cover"/></p>
      <p><a href="chapter2.xhtml">Internal link</a> <a href="https://example.com/read">External link</a></p>
      <script>evil()</script>
    </body>
    </html>
    """

    private static let chapterTwo = """
    <?xml version="1.0" encoding="UTF-8"?>
    <html xmlns="http://www.w3.org/1999/xhtml">
    <head><title>Chapter Two</title></head>
    <body>
      <h2>Chapter Two</h2>
      <p>Second chapter text.</p>
    </body>
    </html>
    """

    private static let chapterTwoWithRemoteImage = """
    <?xml version="1.0" encoding="UTF-8"?>
    <html xmlns="http://www.w3.org/1999/xhtml">
    <head><title>Chapter Two</title></head>
    <body>
      <h2>Chapter Two</h2>
      <p>Second chapter text.</p>
      <p><img src="https://cdn.example.invalid/never-fetch.png" alt="Remote"/></p>
    </body>
    </html>
    """

    private static let nav = """
    <?xml version="1.0" encoding="UTF-8"?>
    <html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops">
    <head><title>Contents</title></head>
    <body><nav epub:type="toc"><ol><li><a href="Text/chapter1.xhtml">Chapter One</a></li></ol></nav></body>
    </html>
    """

    private static let extraChapter = """
    <?xml version="1.0" encoding="UTF-8"?>
    <html xmlns="http://www.w3.org/1999/xhtml">
    <head><title>Extra</title></head>
    <body><p>This chapter is not in the spine.</p></body>
    </html>
    """

    func testValidEPUBImportsAndArchivesPermanently() async throws {
        let fixture = try makeEPUB(entries: validEntries())
        defer { try? FileManager.default.removeItem(at: fixture) }

        let imported = try await EPUBImporter().load(from: fixture)
        let document = imported.document

        XCTAssertEqual(document.title, "A Tiny Book")
        XCTAssertEqual(document.author, "Ada Lovelace")
        XCTAssertEqual(document.kind, .epub)
        XCTAssertEqual(imported.images.count, 1)

        let html = document.bodyHTML
        XCTAssertTrue(html.contains("First chapter text."))
        XCTAssertTrue(html.contains("Second chapter text."))
        XCTAssertTrue(document.plainText.contains("First chapter text."))
        XCTAssertTrue(document.plainText.contains("Second chapter text."))

        let firstChapter = try XCTUnwrap(html.range(of: "First chapter text."))
        let secondChapter = try XCTUnwrap(html.range(of: "Second chapter text."))
        XCTAssertLessThan(firstChapter.lowerBound, secondChapter.lowerBound)

        XCTAssertFalse(html.contains("This chapter is not in the spine."))
        XCTAssertFalse(html.contains("<script"))
        XCTAssertFalse(html.contains("onclick"))
        XCTAssertFalse(html.contains("onload"))
        XCTAssertFalse(html.contains("<iframe"))
        XCTAssertFalse(html.contains("book.css"))
        XCTAssertFalse(html.contains("color: red"))
        XCTAssertFalse(html.contains("chapter2.xhtml"))
        XCTAssertTrue(html.contains("https://example.com/read"))
        XCTAssertTrue(html.contains(HTMLProcessor.importedImageHost))

        let libraryRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("posterior-epub-library-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: libraryRoot) }

        let storage = ReaderStorage(rootDirectory: libraryRoot)
        try await storage.prepare()
        let archiver = OfflineArchiver(storage: storage)
        let outcome = try await archiver.archive(
            imported: imported,
            now: Date(timeIntervalSince1970: 1_800_000_000)
        )
        let article = outcome.article

        XCTAssertEqual(article.kind, .epub)
        XCTAssertEqual(article.title, "A Tiny Book")
        XCTAssertEqual(article.author, "Ada Lovelace")
        XCTAssertEqual(article.sourceLabel, "EPUB")
        XCTAssertNil(article.expiresAt)
        XCTAssertTrue(article.isPermanent)
        XCTAssertEqual(article.imageCount, 1)
        XCTAssertEqual(article.degradedImageCount, 0)
        XCTAssertGreaterThan(article.byteCount, 0)

        let stored = try await storage.readArticle(id: article.id)
        XCTAssertEqual(stored.meta.kind, .epub)
        XCTAssertTrue(stored.html.contains("First chapter text."))
        XCTAssertTrue(stored.html.contains("Second chapter text."))
        XCTAssertTrue(stored.html.contains("assets/img-"))
        XCTAssertFalse(stored.html.contains(HTMLProcessor.importedImageHost))
        XCTAssertTrue(stored.plainText.contains("Second chapter text."))
        let listed = try await storage.listArticles()
        XCTAssertEqual(listed.map(\.id), [article.id])
    }

    func testEPUBDoesNotFetchExternalImages() async throws {
        let fixture = try makeEPUB(entries: validEntries(chapterTwo: Self.chapterTwoWithRemoteImage))
        defer { try? FileManager.default.removeItem(at: fixture) }

        let imported = try await EPUBImporter().load(from: fixture)
        XCTAssertEqual(imported.images.count, 1)

        let libraryRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("posterior-epub-library-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: libraryRoot) }

        let storage = ReaderStorage(rootDirectory: libraryRoot)
        try await storage.prepare()
        let outcome = try await OfflineArchiver(storage: storage).archive(imported: imported)
        XCTAssertEqual(outcome.article.imageCount, 1)
        XCTAssertEqual(outcome.article.degradedImageCount, 1)

        let stored = try await storage.readArticle(id: outcome.article.id)
        XCTAssertTrue(stored.html.contains("[Image unavailable: Remote]"))
        XCTAssertFalse(stored.html.contains("never-fetch.png"))
        XCTAssertFalse(stored.html.contains("cdn.example.invalid"))
    }

    func testEPUBRejectsTraversalAndAbsolutePaths() async throws {
        for path in ["../outside.xhtml", "/outside.xhtml", "nested/../../outside.xhtml"] {
            var entries = validEntries()
            entries.append(TestEntry(path: path, data: Data("outside".utf8)))
            let fixture = try makeEPUB(entries: entries)
            defer { try? FileManager.default.removeItem(at: fixture) }

            do {
                _ = try await EPUBImporter().load(from: fixture)
                XCTFail("Expected the unsafe path \(path) to be refused.")
            } catch let error as EPUBImportError {
                XCTAssertEqual(error, .unsafeEntryPath, path)
            } catch {
                XCTFail("Unexpected error for \(path): \(error)")
            }
        }
    }

    func testEPUBRefusesFilesOverTheConfiguredCap() async throws {
        let fixture = try makeEPUB(entries: validEntries())
        defer { try? FileManager.default.removeItem(at: fixture) }

        let attributes = try FileManager.default.attributesOfItem(atPath: fixture.path)
        let size = try XCTUnwrap(attributes[.size] as? NSNumber)
        let cap = size.intValue - 1
        let importer = EPUBImporter(limits: EPUBImportLimits(maxFileBytes: cap))

        do {
            _ = try await importer.load(from: fixture)
            XCTFail("Expected the file-size cap to be enforced.")
        } catch let error as EPUBImportError {
            XCTAssertEqual(error, .fileTooLarge(maxBytes: cap))
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testEPUBRefusesArchivesOverTheEntryCountCap() async throws {
        let fixture = try makeEPUB(entries: validEntries())
        defer { try? FileManager.default.removeItem(at: fixture) }

        let importer = EPUBImporter(limits: EPUBImportLimits(maxEntryCount: 2))
        do {
            _ = try await importer.load(from: fixture)
            XCTFail("Expected the entry-count cap to be enforced.")
        } catch let error as EPUBImportError {
            XCTAssertEqual(error, .tooManyEntries(maxCount: 2))
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testEPUBRefusesEntryTotalChapterSpineAndContentCaps() async throws {
        try await assertLoadError(
            .entryTooLarge(maxBytes: 64),
            entries: validEntries(),
            limits: EPUBImportLimits(maxEntryBytes: 64)
        )
        try await assertLoadError(
            .totalTooLarge(maxBytes: 100),
            entries: validEntries(),
            limits: EPUBImportLimits(maxTotalUncompressedBytes: 100)
        )
        try await assertLoadError(
            .chapterTooLarge(maxBytes: 128),
            entries: validEntries(),
            limits: EPUBImportLimits(maxXHTMLBytes: 128)
        )
        try await assertLoadError(
            .tooManyChapters(maxCount: 1),
            entries: validEntries(),
            limits: EPUBImportLimits(maxSpineItems: 1)
        )
        try await assertLoadError(
            .tooManyHTMLElements(maxCount: 16),
            entries: validEntries(),
            limits: EPUBImportLimits(maxHTMLElementsPerChapter: 16)
        )
        try await assertLoadError(
            .contentTooLarge(maxBytes: 16),
            entries: validEntries(),
            limits: EPUBImportLimits(maxSerializedChapterBytes: 16)
        )
        try await assertLoadError(
            .contentTooLarge(maxBytes: 16),
            entries: validEntries(),
            limits: EPUBImportLimits(maxTotalSerializedBytes: 16)
        )
    }

    func testEPUBRefusesTooManyUniqueImageReferences() async throws {
        try await assertLoadError(
            .tooManyImageReferences(maxCount: 512),
            entries: validEntries(
                chapterOne: chapterWithImageReferences(count: 513)
            )
        )
    }

    func testEPUBRefusesImageElementFlood() async throws {
        try await assertLoadError(
            .tooManyImageElements(maxCount: 4),
            entries: validEntries(
                chapterOne: chapterWithImageReferences(count: 5, sameSource: true)
            ),
            limits: EPUBImportLimits(maxImageElementsPerChapter: 4)
        )
    }

    func testEPUBImageCountByteAndTotalLimits() async throws {
        let fixture = try makeEPUB(entries: entriesWithTwoImages())
        defer { try? FileManager.default.removeItem(at: fixture) }

        let countLimited = try await EPUBImporter(
            limits: EPUBImportLimits(maxImageCount: 1)
        ).load(from: fixture)
        XCTAssertEqual(countLimited.images.count, 1)

        let byteLimited = try await EPUBImporter(
            limits: EPUBImportLimits(maxImageBytes: 8)
        ).load(from: fixture)
        XCTAssertEqual(byteLimited.images.count, 0)

        let totalLimited = try await EPUBImporter(
            limits: EPUBImportLimits(maxTotalImageBytes: 100)
        ).load(from: fixture)
        XCTAssertEqual(totalLimited.images.count, 1)
    }

    func testEPUBActualReadBudgetCatchesUnderreportedEntrySize() async throws {
        let padding = String(repeating: "A", count: 900_000)
        let largeChapter = """
        <?xml version="1.0" encoding="UTF-8"?>
        <html xmlns="http://www.w3.org/1999/xhtml">
        <head><title>Large Chapter</title></head>
        <body><p>\(padding)</p></body>
        </html>
        """
        let fixture = try makeEPUB(entries: validEntries(chapterOne: largeChapter))
        defer { try? FileManager.default.removeItem(at: fixture) }
        try patchCentralUncompressedSize(
            at: fixture,
            entryPath: "OEBPS/Text/chapter1.xhtml",
            to: 16
        )

        let cap = 400_000
        do {
            _ = try await EPUBImporter(
                limits: EPUBImportLimits(maxTotalUncompressedBytes: cap)
            ).load(from: fixture)
            XCTFail("Expected the actual read budget to be enforced.")
        } catch let error as EPUBImportError {
            XCTAssertEqual(error, .totalTooLarge(maxBytes: cap))
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testEPUBRejectsChapterRelativeImageEscape() async throws {
        let chapter = Self.chapterOne.replacingOccurrences(
            of: "../Images/cover.png",
            with: "../../../outside.png"
        )
        try await assertLoadError(
            .unsafeEntryPath,
            entries: validEntries(chapterOne: chapter)
        )
    }

    func testEPUBRejectsSymlinkAndDuplicateEntries() async throws {
        var withSymlink = validEntries()
        withSymlink.append(
            TestEntry(
                path: "OEBPS/evil-link",
                data: Data("../outside".utf8),
                compression: .none,
                type: .symlink
            )
        )
        try await assertLoadError(.unsafeEntryPath, entries: withSymlink)

        var withDuplicate = validEntries()
        withDuplicate.append(
            TestEntry(
                path: "OEBPS/Text/extra.xhtml",
                data: Data("duplicate".utf8)
            )
        )
        try await assertLoadError(.duplicateEntry, entries: withDuplicate)
    }

    func testEPUBRejectsDRMRightsAndEncryptedResources() async throws {
        var rights = validEntries()
        rights.append(
            TestEntry(path: "META-INF/rights.xml", data: Data("<rights/>".utf8))
        )
        try await assertLoadError(.encryptedContent, entries: rights)

        var sinf = validEntries()
        sinf.append(
            TestEntry(path: "META-INF/sinf.xml", data: Data("<sinf/>".utf8))
        )
        try await assertLoadError(.encryptedContent, entries: sinf)

        var encryptedKey = validEntries()
        encryptedKey.append(
            TestEntry(
                path: "META-INF/encryption.xml",
                data: Data(
                    encryptionXML(
                        algorithm: "http://www.idpf.org/2008/embedding",
                        target: "OEBPS/Text/chapter1.xhtml",
                        includeEncryptedKey: true
                    ).utf8
                )
            )
        )
        try await assertLoadError(.encryptedContent, entries: encryptedKey)

        var nonFont = validEntries()
        nonFont.append(
            TestEntry(
                path: "META-INF/encryption.xml",
                data: Data(
                    encryptionXML(
                        algorithm: "http://www.idpf.org/2008/embedding",
                        target: "OEBPS/Text/chapter1.xhtml"
                    ).utf8
                )
            )
        )
        try await assertLoadError(.encryptedContent, entries: nonFont)
    }

    func testEPUBAllowsOnlyManifestFontObfuscation() async throws {
        let algorithm = "http://www.idpf.org/2008/embedding"
        var valid = entriesWithFont()
        valid.append(
            TestEntry(
                path: "META-INF/encryption.xml",
                data: Data(
                    encryptionXML(
                        algorithm: algorithm,
                        target: "OEBPS/Fonts/book.otf"
                    ).utf8
                )
            )
        )
        let fixture = try makeEPUB(entries: valid)
        defer { try? FileManager.default.removeItem(at: fixture) }
        _ = try await EPUBImporter().load(from: fixture)

        var wrongAlgorithm = entriesWithFont()
        wrongAlgorithm.append(
            TestEntry(
                path: "META-INF/encryption.xml",
                data: Data(
                    encryptionXML(
                        algorithm: "http://www.w3.org/2001/04/xmlenc#aes128-cbc",
                        target: "OEBPS/Fonts/book.otf"
                    ).utf8
                )
            )
        )
        try await assertLoadError(.encryptedContent, entries: wrongAlgorithm)

        var wrongMediaType = entriesWithFont(mediaType: "application/octet-stream")
        wrongMediaType.append(
            TestEntry(
                path: "META-INF/encryption.xml",
                data: Data(
                    encryptionXML(
                        algorithm: algorithm,
                        target: "OEBPS/Fonts/book.otf"
                    ).utf8
                )
            )
        )
        try await assertLoadError(.encryptedContent, entries: wrongMediaType)
    }

    func testEPUBRefusesAppleFixedLayout() async throws {
        let displayOptions = """
        <?xml version="1.0" encoding="UTF-8"?>
        <display_options>
          <platform name="*">
            <option name="fixed-layout">true</option>
          </platform>
        </display_options>
        """
        var entries = validEntries()
        entries.append(
            TestEntry(
                path: "META-INF/com.apple.ibooks.display-options.xml",
                data: Data(displayOptions.utf8)
            )
        )
        try await assertLoadError(.fixedLayout, entries: entries)
    }

    func testEPUBRefusesEPUB3PrePaginatedProperties() async throws {
        let manifestPackage = Self.packageXML.replacingOccurrences(
            of: "<item id=\"chapter-one\" href=\"Text/chapter1.xhtml\" media-type=\"application/xhtml+xml\"/>",
            with: "<item id=\"chapter-one\" href=\"Text/chapter1.xhtml\" media-type=\"application/xhtml+xml\" properties=\"rendition:layout-pre-paginated\"/>"
        )
        try await assertLoadError(
            .fixedLayout,
            entries: validEntries(packageXML: manifestPackage)
        )

        let spinePackage = Self.packageXML.replacingOccurrences(
            of: "<itemref idref=\"chapter-one\"/>",
            with: "<itemref idref=\"chapter-one\" properties=\"rendition:layout-pre-paginated\"/>"
        )
        try await assertLoadError(
            .fixedLayout,
            entries: validEntries(packageXML: spinePackage)
        )
    }

    func testEPUBDeduplicatesIdenticalImages() async throws {
        let fixture = try makeEPUB(entries: entriesWithTwoImages())
        defer { try? FileManager.default.removeItem(at: fixture) }

        let imported = try await EPUBImporter().load(from: fixture)
        XCTAssertEqual(imported.images.count, 2)

        let prepared = try await preparedStorage()
        defer { try? FileManager.default.removeItem(at: prepared.root) }
        let outcome = try await OfflineArchiver(storage: prepared.storage)
            .archive(imported: imported)

        XCTAssertEqual(outcome.article.imageCount, 1)
        XCTAssertEqual(outcome.article.degradedImageCount, 0)
        let assets = prepared.storage.readerRoot
            .appendingPathComponent("Offline", isDirectory: true)
            .appendingPathComponent(outcome.article.id, isDirectory: true)
            .appendingPathComponent("assets", isDirectory: true)
        let files = try FileManager.default.contentsOfDirectory(
            at: assets,
            includingPropertiesForKeys: nil,
            options: []
        )
        XCTAssertEqual(files.count, 1)
    }

    func testLibraryStoreImportsPermanentBook() async throws {
        let fixture = try makeEPUB(entries: validEntries())
        defer { try? FileManager.default.removeItem(at: fixture) }

        let prepared = try await preparedStorage()
        defer { try? FileManager.default.removeItem(at: prepared.root) }
        let library = await LibraryStore(storage: prepared.storage)
        await library.load()

        let imported = await library.importEPUB(from: fixture)
        let error = await library.errorMessage
        XCTAssertTrue(imported, error ?? "Import failed.")
        let articles = await library.articles
        XCTAssertEqual(articles.count, 1)
        XCTAssertEqual(articles.first?.kind, .epub)
        XCTAssertNil(articles.first?.expiresAt)
        XCTAssertEqual(articles.first?.sourceLabel, "EPUB")
    }

    // MARK: - Fixture

    private struct TestEntry {
        let path: String
        let data: Data
        var compression: CompressionMethod = .deflate
        var type: Entry.EntryType = .file

        init(
            path: String,
            data: Data,
            compression: CompressionMethod = .deflate,
            type: Entry.EntryType = .file
        ) {
            self.path = path
            self.data = data
            self.compression = compression
            self.type = type
        }
    }

    private enum FixtureError: Error {
        case centralDirectoryEntryNotFound
    }

    private func validEntries(
        chapterOne: String = EPUBImportTests.chapterOne,
        chapterTwo: String = EPUBImportTests.chapterTwo,
        packageXML: String = EPUBImportTests.packageXML
    ) -> [TestEntry] {
        [
            TestEntry(
                path: "mimetype",
                data: Data("application/epub+zip".utf8),
                compression: .none
            ),
            TestEntry(path: "META-INF/container.xml", data: Data(Self.containerXML.utf8)),
            TestEntry(path: "OEBPS/content.opf", data: Data(packageXML.utf8)),
            TestEntry(path: "OEBPS/nav.xhtml", data: Data(Self.nav.utf8)),
            TestEntry(path: "OEBPS/Text/chapter1.xhtml", data: Data(chapterOne.utf8)),
            TestEntry(path: "OEBPS/Text/chapter2.xhtml", data: Data(chapterTwo.utf8)),
            TestEntry(path: "OEBPS/Text/extra.xhtml", data: Data(Self.extraChapter.utf8)),
            TestEntry(path: "OEBPS/Styles/book.css", data: Data("p { color: red; }".utf8)),
            TestEntry(path: "OEBPS/Images/cover.png", data: Self.coverPNG),
        ]
    }

    private func makeEPUB(entries: [TestEntry]) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("posterior-epub-\(UUID().uuidString).epub")
        let archive = try Archive(url: url, accessMode: .create)
        for entry in entries {
            try archive.addEntry(
                with: entry.path,
                type: entry.type,
                uncompressedSize: Int64(entry.data.count),
                compressionMethod: entry.compression
            ) { position, size in
                let start = Int(position)
                guard start >= 0, start < entry.data.count else { return Data() }
                let end = min(start + size, entry.data.count)
                return entry.data.subdata(in: start..<end)
            }
        }
        return url
    }

    private func assertLoadError(
        _ expected: EPUBImportError,
        entries: [TestEntry],
        limits: EPUBImportLimits = .standard,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async throws {
        let fixture = try makeEPUB(entries: entries)
        defer { try? FileManager.default.removeItem(at: fixture) }

        do {
            _ = try await EPUBImporter(limits: limits).load(from: fixture)
            XCTFail("Expected \(expected) to be thrown.", file: file, line: line)
        } catch let error as EPUBImportError {
            XCTAssertEqual(error, expected, file: file, line: line)
        } catch {
            XCTFail("Unexpected error: \(error)", file: file, line: line)
        }
    }

    private func preparedStorage() async throws -> (storage: ReaderStorage, root: URL) {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("posterior-epub-library-\(UUID().uuidString)", isDirectory: true)
        let storage = ReaderStorage(rootDirectory: root)
        try await storage.prepare()
        return (storage, root)
    }

    private func entriesWithTwoImages() -> [TestEntry] {
        let package = Self.packageXML.replacingOccurrences(
            of: "<item id=\"cover\" href=\"Images/cover.png\" media-type=\"image/png\"/>",
            with: """
            <item id="cover" href="Images/cover.png" media-type="image/png"/>
                <item id="cover-copy" href="Images/cover-copy.png" media-type="image/png"/>
            """
        )
        let chapter = Self.chapterOne.replacingOccurrences(
            of: "<p><img src=\"../Images/cover.png\" alt=\"Cover\"/></p>",
            with: """
            <p><img src="../Images/cover.png" alt="Cover"/></p>
                  <p><img src="../Images/cover-copy.png" alt="Cover copy"/></p>
            """
        )
        var entries = validEntries(chapterOne: chapter, packageXML: package)
        entries.append(TestEntry(path: "OEBPS/Images/cover-copy.png", data: Self.coverPNG))
        return entries
    }

    private func packageWithFont(mediaType: String = "font/otf") -> String {
        Self.packageXML.replacingOccurrences(
            of: "</manifest>",
            with: """
            <item id="font" href="Fonts/book.otf" media-type="\(mediaType)"/>
              </manifest>
            """
        )
    }

    private func entriesWithFont(mediaType: String = "font/otf") -> [TestEntry] {
        var entries = validEntries(packageXML: packageWithFont(mediaType: mediaType))
        entries.append(
            TestEntry(
                path: "OEBPS/Fonts/book.otf",
                data: Data("font".utf8),
                compression: .none
            )
        )
        return entries
    }

    private func encryptionXML(
        algorithm: String,
        target: String,
        includeEncryptedKey: Bool = false
    ) -> String {
        let key = includeEncryptedKey ? "<enc:EncryptedKey/>" : ""
        return """
        <?xml version="1.0" encoding="UTF-8"?>
        <encryption xmlns="urn:oasis:names:tc:opendocument:xmlns:container" xmlns:enc="http://www.w3.org/2001/04/xmlenc#">
          \(key)
          <enc:EncryptedData>
            <enc:EncryptionMethod Algorithm="\(algorithm)"/>
            <enc:CipherData><enc:CipherReference URI="\(target)"/></enc:CipherData>
          </enc:EncryptedData>
        </encryption>
        """
    }

    private func chapterWithImageReferences(count: Int, sameSource: Bool = false) -> String {
        var body = ""
        for index in 0..<count {
            let source = sameSource ? "../Images/cover.png" : "../Images/missing-\(index).png"
            body += "<p><img src=\"\(source)\" alt=\"Image \(index)\"/></p>\n"
        }
        return """
        <?xml version="1.0" encoding="UTF-8"?>
        <html xmlns="http://www.w3.org/1999/xhtml">
        <head><title>Many images</title></head>
        <body>\(body)</body>
        </html>
        """
    }

    private func patchCentralUncompressedSize(
        at url: URL,
        entryPath: String,
        to value: UInt32
    ) throws {
        var bytes = try Data(contentsOf: url)
        let signature = Data([0x50, 0x4B, 0x01, 0x02])
        let name = Data(entryPath.utf8)
        var searchStart = 0

        while let range = bytes.range(
            of: signature,
            options: [],
            in: searchStart..<bytes.count
        ) {
            let offset = range.lowerBound
            guard offset + 46 <= bytes.count else { break }
            let nameLength = Int(readUInt16(in: bytes, at: offset + 28))
            let extraLength = Int(readUInt16(in: bytes, at: offset + 30))
            let commentLength = Int(readUInt16(in: bytes, at: offset + 32))
            let nameStart = offset + 46
            let nameEnd = nameStart + nameLength
            guard nameEnd <= bytes.count else {
                searchStart = offset + 4
                continue
            }

            if bytes.subdata(in: nameStart..<nameEnd) == name {
                writeUInt32(&bytes, value, at: offset + 24)
                try bytes.write(to: url, options: .atomic)
                return
            }
            let next = nameEnd + extraLength + commentLength
            searchStart = next > offset ? next : offset + 4
        }
        throw FixtureError.centralDirectoryEntryNotFound
    }

    private func readUInt16(in data: Data, at offset: Int) -> UInt16 {
        UInt16(data[offset]) | (UInt16(data[offset + 1]) << 8)
    }

    private func writeUInt32(_ data: inout Data, _ value: UInt32, at offset: Int) {
        var littleEndian = value.littleEndian
        let bytes = withUnsafeBytes(of: &littleEndian) { Array($0) }
        data.replaceSubrange(offset..<(offset + 4), with: bytes)
    }
}
