import Foundation

enum ReaderTemplate {
    static func readerScale(for fontSize: Double) -> Double {
        min(max(fontSize / 19, 0.75), 1.45)
    }

    static func document(
        for document: ReaderDocument,
        readerFontSize: Double = 19,
        vote: PostVoteState? = nil,
        includeVoting: Bool = false,
        voterSignedIn: Bool = false
    ) -> String {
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
        let voting = includeVoting
            ? votingSection(
                vote: vote ?? PostVoteState(scoreText: document.scoreText, currentUserVote: nil),
                signedIn: voterSignedIn
            )
            : ""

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
            \(voting)
            <footer class="post-footer">\(footer)</footer>
          </main>
          <script src="../../Assets/katex/katex.min.js"></script>
          <script src="../../Assets/katex/contrib/auto-render.min.js"></script>
          <script src="../../Assets/reader.js"></script>
        </body>
        </html>
        """
    }

    private static func votingSection(vote: PostVoteState, signedIn: Bool) -> String {
        let direction = vote.direction?.rawValue ?? ""
        let upActive = direction == "up" ? " is-active" : ""
        let downActive = direction == "down" ? " is-active" : ""
        return """
        <section class="post-voting" id="post-voting" aria-label="Vote on this post" data-signed-in="\(signedIn ? "true" : "false")">
          <button class="post-vote-button\(upActive)" type="button" data-posterior-vote="up" aria-label="Upvote" aria-pressed="\(direction == "up")">
            <svg viewBox="0 0 24 24" aria-hidden="true"><path d="M12 4.4 2.8 19.6h18.4L12 4.4Z"/></svg>
          </button>
          <span class="post-vote-score"><span data-vote-score>\(HTMLProcessor.escapeHTML(vote.scoreText))</span> points</span>
          <button class="post-vote-button\(downActive)" type="button" data-posterior-vote="down" aria-label="Downvote" aria-pressed="\(direction == "down")">
            <svg viewBox="0 0 24 24" aria-hidden="true"><path d="M12 19.6 2.8 4.4h18.4L12 19.6Z"/></svg>
          </button>
          <span class="post-vote-status" data-vote-status hidden></span>
        </section>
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
