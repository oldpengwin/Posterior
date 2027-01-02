import Foundation
import SwiftSoup

/// The EA Forum's GraphQL sits behind a Vercel challenge that has occasionally
/// refused even a browser-context fetch. The public RSS document is not behind
/// that challenge, so it is the reliable feed source: ten recent posts, each
/// with its full HTML body, author and timestamp.
enum EAForumRSS {
    private struct Item {
        var title = ""
        var descriptionHTML = ""
        var link = ""
        var guid = ""
        var creator = ""
        var pubDate = ""
    }

    private final class Parser: NSObject, XMLParserDelegate {
        var items: [Item] = []
        private var current: Item?
        private var textElement: String?
        private var buffer = ""

        func parser(
            _ parser: XMLParser,
            didStartElement elementName: String,
            namespaceURI: String?,
            qualifiedName qName: String?,
            attributes attributeDict: [String: String] = [:]
        ) {
            if elementName == "item" {
                current = Item()
                textElement = nil
                buffer = ""
                return
            }
            guard current != nil else { return }
            textElement = elementName
            buffer = ""
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            guard textElement != nil else { return }
            buffer += string
        }

        func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
            guard textElement != nil else { return }
            buffer += String(decoding: CDATABlock, as: UTF8.self)
        }

        func parser(
            _ parser: XMLParser,
            didEndElement elementName: String,
            namespaceURI: String?,
            qualifiedName qName: String?
        ) {
            guard var item = current else { return }
            switch elementName {
            case "title":
                item.title = buffer
            case "description":
                item.descriptionHTML = buffer
            case "link":
                item.link = buffer
            case "guid":
                item.guid = buffer
            case "dc:creator":
                item.creator = buffer
            case "pubDate":
                item.pubDate = buffer
            default:
                break
            }
            current = item
            textElement = nil
            buffer = ""
            if elementName == "item" {
                items.append(item)
                current = nil
            }
        }
    }

    static func posts(from data: Data) throws -> [LWPost] {
        let parser = Parser()
        let xml = XMLParser(data: data)
        xml.delegate = parser
        guard xml.parse(), xml.parserError == nil else {
            throw APIError.malformedResponse
        }

        let dateFormatter = DateFormatter()
        dateFormatter.locale = Locale(identifier: "en_US_POSIX")
        dateFormatter.timeZone = TimeZone(secondsFromGMT: 0)
        dateFormatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss Z"

        return parser.items.compactMap { item in
            let title = item.title.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty, !item.link.isEmpty else { return nil }
            let linkURL = URL(string: item.link.trimmingCharacters(in: .whitespacesAndNewlines))
            let path = linkURL?.pathComponents ?? []
            let postIndex = path.firstIndex(of: "posts")
            let idFromPath = postIndex.flatMap { path.indices.contains($0 + 1) ? path[$0 + 1] : nil }
            let slug = postIndex.flatMap { path.indices.contains($0 + 2) ? path[$0 + 2] : nil }
            let id = idFromPath ?? item.guid.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !id.isEmpty else { return nil }

            let body = item.descriptionHTML
            let plain = (try? SwiftSoup.parseBodyFragment(body).text()) ?? body
            let words = plain.split(whereSeparator: \.isWhitespace).count
            let creator = item.creator.trimmingCharacters(in: .whitespacesAndNewlines)
            let author = creator.isEmpty
                ? nil
                : LWUser(id: "rss-\(creator)", displayName: creator, username: creator)

            return LWPost(
                id: id,
                title: title,
                slug: slug,
                pageUrl: item.link,
                postedAt: dateFormatter.date(from: item.pubDate),
                modifiedAt: nil,
                frontpageDate: nil,
                curatedDate: nil,
                baseScore: nil,
                commentCount: nil,
                wordCount: words,
                readTimeMinutes: nil,
                voteCount: nil,
                isBookmarked: nil,
                currentUserVote: nil,
                draft: nil,
                user: author,
                coauthors: nil,
                tags: nil,
                contents: LWRevision(html: body, markdown: nil, originalContents: nil),
                socialPreviewData: nil
            )
        }
    }
}
