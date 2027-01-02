import Foundation
import SwiftSoup

struct ArticleContent: Sendable, Equatable {
    let html: String
    let plainText: String
}

enum HTMLProcessorError: Error, Sendable {
    case missingBody
    case invalidHTML
    case tooManyImageElements(maxCount: Int)
    case tooManyElements(maxCount: Int)
}

nonisolated enum HTMLProcessor {
    static let baseURL = URL(string: "https://www.lesswrong.com")!
    static let importedImageHost = "epub.posterior.invalid"
    private static let allowedLinkSchemes: Set<String> = ["http", "https", "mailto"]
    private static let allowedImageSchemes: Set<String> = ["http", "https"]
    private static let blockTags: Set<String> = [
        "p", "h1", "h2", "h3", "h4", "h5", "h6", "li", "blockquote", "pre",
        "figcaption", "dt", "dd", "td", "th", "summary",
    ]
    private static let blockSelector = "p, h1, h2, h3, h4, h5, h6, li, blockquote, pre, figcaption, dt, dd, td, th, summary"

    static func sanitizeAndExtract(
        _ html: String,
        baseURL: URL = HTMLProcessor.baseURL
    ) throws -> ArticleContent {
        let clean = try cleaned(html, baseURL: baseURL)
        guard let body = clean.body() else { throw HTMLProcessorError.missingBody }
        try normalizeLinks(in: body, baseURL: baseURL)
        try normalizeImages(in: body, baseURL: baseURL)
        let safeHTML = try body.html()
        let plainText = try extractPlainText(from: body)
        return ArticleContent(html: safeHTML, plainText: plainText)
    }

    static func sanitize(_ html: String, baseURL: URL = HTMLProcessor.baseURL) throws -> String {
        try sanitizeAndExtract(html, baseURL: baseURL).html
    }

    /// Imported books are already local files. Their images are identified by a
    /// private, never-fetched URL until the archiver replaces them with assets.
    static func importedImageMarker(index: Int) -> String {
        "https://\(importedImageHost)/image/\(index)"
    }

    /// Parses and sanitizes an EPUB chapter once, assigning markers through
    /// `markerForImage` as image references are encountered. SVG wrappers are
    /// converted to ordinary images so the reader theme can display them.
    static func prepareEPUBChapter(
        _ html: String,
        maxImageElements: Int,
        maxElements: Int,
        markerForImage: (String) throws -> String
    ) throws -> ArticleContent {
        try enforceElementLimit(html, maxCount: maxElements)
        try enforceImageElementLimit(html, maxCount: maxImageElements)

        let dirty: Document
        do {
            dirty = try SwiftSoup.parse(html, baseURL.absoluteString)
        } catch {
            throw HTMLProcessorError.invalidHTML
        }
        guard let body = dirty.body() else { throw HTMLProcessorError.missingBody }
        try enforceImageElementLimit(in: body, maxCount: maxImageElements)

        var markersBySource: [String: String] = [:]
        func marker(for source: String) throws -> String {
            if let existing = markersBySource[source] {
                return existing
            }
            let marker = try markerForImage(source)
            markersBySource[source] = marker
            return marker
        }

        for image in try body.select("img[src]") {
            let source = try image.attr("src").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !source.isEmpty else { continue }
            let marker = try marker(for: source)
            try image.attr("src", marker)
            try image.removeAttr("srcset")
            try image.removeAttr("sizes")
        }

        for image in try body.select("svg image") {
            let source = try importedSVGImageSource(image)
            guard !source.isEmpty else { continue }
            let marker = try marker(for: source)
            let replacement = try Element(Tag.valueOf("img"), "")
            try replacement.attr("src", marker)
            for name in ["alt", "title", "width", "height"] {
                let value = try image.attr(name)
                if !value.isEmpty {
                    try replacement.attr(name, value)
                }
            }
            if (try replacement.attr("alt")).isEmpty {
                try replacement.attr("alt", "")
            }
            try image.replaceWith(replacement)
        }

        let clean = try cleaned(dirty, preserveRelativeLinks: true)
        guard let cleanBody = clean.body() else { throw HTMLProcessorError.missingBody }
        try normalizeImportedLinks(in: cleanBody)
        try normalizeImportedImages(in: cleanBody)
        let safeHTML = try cleanBody.html()
        let plainText = try extractPlainText(from: cleanBody)
        return ArticleContent(html: safeHTML, plainText: plainText)
    }

    static func imageURLs(
        in html: String,
        baseURL: URL = HTMLProcessor.baseURL
    ) throws -> [URL] {
        let document = try SwiftSoup.parse(html, baseURL.absoluteString)
        let images = try document.select("img[src]")
        var seen = Set<String>()
        var urls: [URL] = []
        for image in images {
            let source = try image.attr("src")
            guard let url = URL(string: source),
                  let scheme = url.scheme?.lowercased(),
                  allowedImageSchemes.contains(scheme) else { continue }
            if seen.insert(url.absoluteString).inserted {
                urls.append(url)
            }
        }
        return urls
    }

    /// Replaces each image whose URL was successfully archived with a local
    /// relative name, and every other image with an honest marker. A saved
    /// article is never left with a remote image that only appears online.
    static func rewriteImages(
        in html: String,
        replacements: [String: String],
        baseURL: URL = HTMLProcessor.baseURL
    ) throws -> String {
        let document = try SwiftSoup.parse(html, baseURL.absoluteString)
        let images = try document.select("img")
        for image in images {
            let source = try image.attr("src")
            if let local = replacements[source], !local.isEmpty {
                try image.attr("src", local)
                try image.removeAttr("srcset")
                try image.removeAttr("sizes")
                try image.attr("loading", "lazy")
                try image.attr("decoding", "async")
            } else {
                try replaceImageWithUnavailableMarker(image)
            }
        }
        guard let body = document.body() else { throw HTMLProcessorError.missingBody }
        return try body.html()
    }

    static func commentsBody(
        comments: [LWComment],
        now: Date = Date(),
        baseURL: URL = HTMLProcessor.baseURL
    ) throws -> String {
        let ids = Set(comments.map(\.id))
        var children: [String: [LWComment]] = [:]
        var roots: [LWComment] = []

        for comment in comments {
            if let parent = comment.parentCommentId, !parent.isEmpty, ids.contains(parent) {
                children[parent, default: []].append(comment)
            } else if let top = comment.topLevelCommentId,
                      !top.isEmpty,
                      top != comment.id,
                      ids.contains(top) {
                children[top, default: []].append(comment)
            } else {
                roots.append(comment)
            }
        }

        var renderedIDs = Set<String>()
        func render(_ comment: LWComment, depth: Int) throws -> String {
            guard !renderedIDs.contains(comment.id) else { return "" }
            renderedIDs.insert(comment.id)

            let raw = comment.contents?.html ?? ""
            let safe = try sanitize(raw, baseURL: baseURL)
            let author = escapeHTML(comment.authorName)
            var metaParts: [String] = ["<span class=\"author\">\(author)</span>"]
            if let score = comment.baseScore {
                metaParts.append("<span>\(escapeHTML(scoreText(score))) points</span>")
            }
            if let postedAt = comment.postedAt {
                metaParts.append("<span>\(escapeHTML(LWPost.ageText(for: postedAt, now: now)))</span>")
            }

            let childHTML = try (children[comment.id] ?? [])
                .map { try render($0, depth: depth + 1) }
                .joined(separator: "\n")
            let nestedChildren = childHTML.isEmpty
                ? ""
                : "<div class=\"comment-children\">\(childHTML)</div>"
            let body = safe.isEmpty ? "" : "<div class=\"comment-body\">\(safe)</div>"

            return """
            <details class="comment-thread" data-depth="\(depth)" open>
              <summary class="comment-summary">
                <span class="comment-disclosure" aria-hidden="true"></span>
                <span class="comment-meta">\(metaParts.joined(separator: "<span>·</span>"))</span>
              </summary>
              \(body)
              \(nestedChildren)
            </details>
            """
        }

        var sections = try roots.map { try render($0, depth: 0) }.joined(separator: "\n")
        // A malformed response with a missing parent or a cycle must not drop
        // otherwise reachable comments. Render any unvisited comments as roots.
        for comment in comments where !renderedIDs.contains(comment.id) {
            let fragment = try render(comment, depth: 0)
            if !fragment.isEmpty {
                sections += "\n\(fragment)"
            }
        }
        return "<div class=\"comments-body\">\(sections)</div>"
    }

    static func escapeHTML(_ value: String) -> String {
        value
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&#39;")
    }

    // MARK: - Cleaning

    private static func enforceElementLimit(_ html: String, maxCount: Int) throws {
        guard maxCount >= 0 else {
            throw HTMLProcessorError.tooManyElements(maxCount: maxCount)
        }
        var count = 0
        var searchStart = html.startIndex
        while let range = html.range(
            of: "<",
            options: [],
            range: searchStart..<html.endIndex
        ) {
            count += 1
            if count > maxCount {
                throw HTMLProcessorError.tooManyElements(maxCount: maxCount)
            }
            searchStart = range.upperBound
        }
    }

    private static func enforceImageElementLimit(_ html: String, maxCount: Int) throws {
        guard maxCount >= 0 else {
            throw HTMLProcessorError.tooManyImageElements(maxCount: maxCount)
        }
        var count = 0
        for tag in ["<img", "<image"] {
            var searchStart = html.startIndex
            while let range = html.range(
                of: tag,
                options: .caseInsensitive,
                range: searchStart..<html.endIndex
            ) {
                count += 1
                if count > maxCount {
                    throw HTMLProcessorError.tooManyImageElements(maxCount: maxCount)
                }
                searchStart = range.upperBound
            }
        }
    }

    private static func enforceImageElementLimit(in body: Element, maxCount: Int) throws {
        let images = try body.select("img").size()
        let svgImages = try body.select("svg image").size()
        if images + svgImages > maxCount {
            throw HTMLProcessorError.tooManyImageElements(maxCount: maxCount)
        }
    }

    private static func cleaned(
        _ html: String,
        preserveRelativeLinks: Bool = false,
        baseURL: URL = HTMLProcessor.baseURL
    ) throws -> Document {
        let dirty: Document
        do {
            dirty = try SwiftSoup.parse(html, baseURL.absoluteString)
        } catch {
            throw HTMLProcessorError.invalidHTML
        }
        return try cleaned(dirty, preserveRelativeLinks: preserveRelativeLinks)
    }

    private static func cleaned(
        _ dirty: Document,
        preserveRelativeLinks: Bool
    ) throws -> Document {
        let whitelist = try makeWhitelist(preserveRelativeLinks: preserveRelativeLinks)
        let cleaner = Cleaner(headWhitelist: nil, bodyWhitelist: whitelist)
        return try cleaner.clean(dirty)
    }

    private static func makeWhitelist(preserveRelativeLinks: Bool) throws -> Whitelist {
        let whitelist = Whitelist.none()
        try whitelist.addTags(
            "a", "abbr", "aside", "b", "blockquote", "br", "caption", "cite",
            "code", "col", "colgroup", "dd", "del", "details", "dfn", "div",
            "dl", "dt", "em", "figcaption", "figure", "h1", "h2", "h3", "h4",
            "h5", "h6", "hr", "i", "img", "ins", "kbd", "li", "mark", "ol",
            "p", "pre", "q", "s", "samp", "section", "small", "span", "strike",
            "strong", "sub", "summary", "sup", "table", "tbody", "td", "tfoot",
            "th", "thead", "time", "tr", "u", "ul", "var"
        )
        try whitelist.addAttributes(
            ":all", "class", "id", "title", "lang", "dir", "aria-label"
        )
        try whitelist.addAttributes("a", "href")
        try whitelist.addAttributes(
            "img", "src", "alt", "width", "height", "loading", "decoding"
        )
        try whitelist.addAttributes("blockquote", "cite")
        try whitelist.addAttributes("q", "cite")
        try whitelist.addAttributes("ol", "start", "reversed", "type")
        try whitelist.addAttributes("li", "value")
        try whitelist.addAttributes("td", "colspan", "rowspan", "scope")
        try whitelist.addAttributes("th", "colspan", "rowspan", "scope")
        try whitelist.addAttributes("details", "open")
        try whitelist.addAttributes("time", "datetime")
        try whitelist.addProtocols("a", "href", "http", "https", "mailto")
        try whitelist.addProtocols("img", "src", "http", "https")
        try whitelist.addProtocols("blockquote", "cite", "http", "https")
        try whitelist.addProtocols("q", "cite", "http", "https")
        whitelist.preserveRelativeLinks(preserveRelativeLinks)
        return whitelist
    }

    private static func normalizeLinks(in body: Element, baseURL: URL) throws {
        let anchors = try body.select("a[href]")
        for anchor in anchors {
            let href = try anchor.attr("href")
            if href.hasPrefix("#") { continue }
            guard let resolved = URL(string: href, relativeTo: baseURL)?.absoluteURL,
                  let scheme = resolved.scheme?.lowercased(),
                  allowedLinkSchemes.contains(scheme) else {
                try anchor.removeAttr("href")
                continue
            }
            try anchor.attr("href", resolved.absoluteString)
        }
    }

    private static func normalizeImages(in body: Element, baseURL: URL) throws {
        let images = try body.select("img")
        for image in images {
            let source = try image.attr("src")
            guard let resolved = URL(string: source, relativeTo: baseURL)?.absoluteURL,
                  let scheme = resolved.scheme?.lowercased(),
                  allowedImageSchemes.contains(scheme) else {
                try replaceImageWithUnavailableMarker(image)
                continue
            }
            try image.attr("src", resolved.absoluteString)
            try image.attr("loading", "lazy")
            try image.attr("decoding", "async")
            try image.removeAttr("srcset")
            try image.removeAttr("sizes")
        }
    }

    private static func normalizeImportedLinks(in body: Element) throws {
        for anchor in try body.select("a[href]") {
            let href = try anchor.attr("href")
            if href.hasPrefix("#") { continue }
            guard let url = URL(string: href),
                  let scheme = url.scheme?.lowercased(),
                  allowedLinkSchemes.contains(scheme) else {
                try anchor.removeAttr("href")
                continue
            }
            try anchor.attr("href", url.absoluteString)
        }
    }

    private static func normalizeImportedImages(in body: Element) throws {
        for image in try body.select("img") {
            let source = try image.attr("src")
            guard let url = URL(string: source),
                  url.scheme?.lowercased() == "https",
                  url.host?.lowercased() == importedImageHost else {
                try replaceImageWithUnavailableMarker(image)
                continue
            }
            try image.attr("src", url.absoluteString)
            try image.attr("loading", "lazy")
            try image.attr("decoding", "async")
            try image.removeAttr("srcset")
            try image.removeAttr("sizes")
        }
    }

    private static func importedSVGImageSource(_ image: Element) throws -> String {
        let xlink = try image.attr("xlink:href").trimmingCharacters(in: .whitespacesAndNewlines)
        if !xlink.isEmpty { return xlink }
        return try image.attr("href").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func replaceImageWithUnavailableMarker(_ image: Element) throws {
        let alt = try image.attr("alt").trimmingCharacters(in: .whitespacesAndNewlines)
        let marker = alt.isEmpty ? "[Image unavailable]" : "[Image unavailable: \(alt)]"
        try image.replaceWith(TextNode(marker, baseURL.absoluteString))
    }

    // MARK: - Text

    private static func extractPlainText(from body: Element) throws -> String {
        let blocks = try body.select(blockSelector)
        var paragraphs: [String] = []
        for block in blocks {
            if hasBlockAncestor(block, body: body) { continue }
            let text = try block.text().trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty { paragraphs.append(text) }
        }
        if paragraphs.isEmpty {
            let text = try body.text().trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty { paragraphs.append(text) }
        }
        return paragraphs.joined(separator: "\n\n")
    }

    private static func hasBlockAncestor(_ element: Element, body: Element) -> Bool {
        var ancestor = element.parent()
        while let current = ancestor, current !== body {
            if blockTags.contains(current.tagName()) { return true }
            ancestor = current.parent()
        }
        return false
    }

    private static func scoreText(_ score: Double) -> String {
        if abs(score.rounded() - score) < 0.01 {
            return String(Int(score.rounded()))
        }
        return String(format: "%.1f", score)
    }
}
