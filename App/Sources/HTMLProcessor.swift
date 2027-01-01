import Foundation
import SwiftSoup

struct ArticleContent: Sendable, Equatable {
    let html: String
    let plainText: String
}

enum HTMLProcessorError: Error, Sendable {
    case missingBody
    case invalidHTML
}

enum HTMLProcessor {
    static let baseURL = URL(string: "https://www.lesswrong.com")!
    private static let allowedLinkSchemes: Set<String> = ["http", "https", "mailto"]
    private static let allowedImageSchemes: Set<String> = ["http", "https"]
    private static let blockTags: Set<String> = [
        "p", "h1", "h2", "h3", "h4", "h5", "h6", "li", "blockquote", "pre",
        "figcaption", "dt", "dd", "td", "th", "summary",
    ]
    private static let blockSelector = "p, h1, h2, h3, h4, h5, h6, li, blockquote, pre, figcaption, dt, dd, td, th, summary"

    static func sanitizeAndExtract(_ html: String) throws -> ArticleContent {
        let clean = try cleaned(html)
        guard let body = clean.body() else { throw HTMLProcessorError.missingBody }
        try normalizeLinks(in: body)
        try normalizeImages(in: body)
        let safeHTML = try body.html()
        let plainText = try extractPlainText(from: body)
        return ArticleContent(html: safeHTML, plainText: plainText)
    }

    static func sanitize(_ html: String) throws -> String {
        try sanitizeAndExtract(html).html
    }

    static func imageURLs(in html: String) throws -> [URL] {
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
        replacements: [String: String]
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
                let alt = try image.attr("alt").trimmingCharacters(in: .whitespacesAndNewlines)
                let marker = alt.isEmpty ? "[Image unavailable]" : "[Image unavailable: \(alt)]"
                try image.replaceWith(TextNode(marker, baseURL.absoluteString))
            }
        }
        guard let body = document.body() else { throw HTMLProcessorError.missingBody }
        return try body.html()
    }

    static func commentsBody(comments: [LWComment], now: Date = Date()) throws -> String {
        var sections: [String] = []
        for comment in comments {
            let raw = comment.contents?.html ?? ""
            let safe = try sanitize(raw)
            guard !safe.isEmpty else { continue }
            let author = escapeHTML(comment.authorName)
            var metaParts: [String] = ["<span class=\"author\">\(author)</span>"]
            if let score = comment.baseScore {
                metaParts.append("<span>\(escapeHTML(scoreText(score))) points</span>")
            }
            if let postedAt = comment.postedAt {
                metaParts.append("<span>\(escapeHTML(LWPost.ageText(for: postedAt, now: now)))</span>")
            }
            sections.append("""
            <section class="comment">
              <div class="comment-meta">\(metaParts.joined(separator: "<span>·</span>"))</div>
              <div class="comment-body">\(safe)</div>
            </section>
            """)
        }
        return sections.joined(separator: "\n")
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

    private static func cleaned(_ html: String) throws -> Document {
        let dirty: Document
        do {
            dirty = try SwiftSoup.parse(html, baseURL.absoluteString)
        } catch {
            throw HTMLProcessorError.invalidHTML
        }
        let whitelist = try makeWhitelist()
        let cleaner = Cleaner(headWhitelist: nil, bodyWhitelist: whitelist)
        return try cleaner.clean(dirty)
    }

    private static func makeWhitelist() throws -> Whitelist {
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
        whitelist.preserveRelativeLinks(false)
        return whitelist
    }

    private static func normalizeLinks(in body: Element) throws {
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

    private static func normalizeImages(in body: Element) throws {
        let images = try body.select("img")
        for image in images {
            let source = try image.attr("src")
            guard let resolved = URL(string: source, relativeTo: baseURL)?.absoluteURL,
                  let scheme = resolved.scheme?.lowercased(),
                  allowedImageSchemes.contains(scheme) else {
                let alt = try image.attr("alt").trimmingCharacters(in: .whitespacesAndNewlines)
                let marker = alt.isEmpty ? "[Image unavailable]" : "[Image unavailable: \(alt)]"
                try image.replaceWith(TextNode(marker, baseURL.absoluteString))
                continue
            }
            try image.attr("src", resolved.absoluteString)
            try image.attr("loading", "lazy")
            try image.attr("decoding", "async")
            try image.removeAttr("srcset")
            try image.removeAttr("sizes")
        }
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
