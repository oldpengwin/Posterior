import Foundation

enum ReaderTemplate {
    static func readerScale(for fontSize: Double) -> Double {
        min(max(fontSize / 19, 0.75), 1.45)
    }

    static func document(for document: ReaderDocument, readerFontSize: Double = 19) -> String {
        let readerScale = readerScale(for: readerFontSize)
        let title = HTMLProcessor.escapeHTML(document.title)
        let context = document.context.map { "<p class=\"post-context\">\(HTMLProcessor.escapeHTML($0))</p>" } ?? ""

        var metaParts: [String] = []
        if !document.author.isEmpty {
            let author = HTMLProcessor.escapeHTML(document.author)
            if let url = safeURL(document.authorURL, schemes: ["http", "https"]) {
                metaParts.append("<span>By <a href=\"\(HTMLProcessor.escapeHTML(url.absoluteString))\">\(author)</a></span>")
            } else {
                metaParts.append("<span>By \(author)</span>")
            }
        }
        if let postedAt = document.postedAt {
            metaParts.append("<time datetime=\"\(HTMLProcessor.escapeHTML(ISO8601DateFormatter().string(from: postedAt)))\">\(HTMLProcessor.escapeHTML(displayDate(postedAt)))</time>")
        }
        if let minutes = document.readTimeMinutes, minutes > 0 {
            metaParts.append("<span>\(minutes) min read</span>")
        }
        let meta = metaParts.isEmpty
            ? ""
            : "<div class=\"meta\">\(metaParts.joined(separator: "<span aria-hidden=\"true\">·</span>"))</div>"
        let score = document.scoreText.map { "<div class=\"score\">\(HTMLProcessor.escapeHTML($0)) points</div>" } ?? ""

        let footer: String
        if let url = safeURL(document.sourceURL, schemes: ["http", "https"]) {
            footer = "<a href=\"\(HTMLProcessor.escapeHTML(url.absoluteString))\">Open on \(HTMLProcessor.escapeHTML(document.forum.title))</a>"
        } else {
            footer = "Posterior"
        }

        return """
        <!doctype html>
        <html lang="en">
        <head>
          <meta charset="utf-8">
          <meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
          <meta name="referrer" content="no-referrer">
          <meta name="color-scheme" content="light dark">
          <meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src 'self' file: data: https:; style-src 'self' 'unsafe-inline' file:; script-src 'self' file:; font-src 'self' file:; connect-src 'none'; media-src 'none'; frame-src 'none'; object-src 'none'; base-uri 'none'; form-action 'none'">
          <link rel="stylesheet" href="../../Assets/katex/katex.min.css">
          <link rel="stylesheet" href="../../Assets/reader.css">
          <style>:root { --reader-scale: \(readerScale); }</style>
          <title>\(title)</title>
        </head>
        <body class="forum-\(document.forum.rawValue)">
          <main class="page">
            <header class="post-header">
              <h1>\(title)</h1>
              \(context)
              \(meta)
              \(score)
            </header>
            <article class="post-body">\(document.bodyHTML)</article>
            <footer class="post-footer">\(footer)</footer>
          </main>
          <script src="../../Assets/katex/katex.min.js"></script>
          <script src="../../Assets/katex/contrib/auto-render.min.js"></script>
          <script src="../../Assets/reader.js"></script>
        </body>
        </html>
        """
    }

    private static func safeURL(_ string: String?, schemes: Set<String>) -> URL? {
        guard let string, let url = URL(string: string),
              let scheme = url.scheme?.lowercased(),
              schemes.contains(scheme) else { return nil }
        return url
    }

    private static func displayDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return formatter.string(from: date)
    }
}
