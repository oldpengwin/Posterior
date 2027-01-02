import Foundation
import Observation
import WebKit

/// Reads the article's rendered headings so the scroll-bar scrubber can show
/// the chapter names the reader is passing and jump to them.
@MainActor
@Observable
final class ReaderChapterController {
    struct Chapter: Identifiable, Sendable {
        let id: Int
        let title: String
        let fraction: Double
    }

    @ObservationIgnored weak var webView: WKWebView?
    var chapters: [Chapter] = []

    func attach(_ webView: WKWebView) {
        self.webView = webView
    }

    func detach() {
        webView = nil
    }

    func refresh() async {
        guard let webView else { return }
        let raw = try? await webView.evaluateJavaScript("""
            window.posteriorChapters ? JSON.stringify(window.posteriorChapters()) : '[]'
        """)
        guard let json = raw as? String,
              let data = json.data(using: .utf8),
              let array = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            return
        }
        chapters = array.compactMap { item in
            guard let id = item["id"] as? NSNumber,
                  let title = item["title"] as? String,
                  let fraction = item["fraction"] as? NSNumber,
                  !title.isEmpty else { return nil }
            return Chapter(
                id: id.intValue,
                title: title,
                fraction: min(max(fraction.doubleValue, 0), 1)
            )
        }
        .sorted { $0.fraction < $1.fraction }
    }

    func scroll(to id: Int) {
        webView?.evaluateJavaScript(
            "window.posteriorScrollToChapter && window.posteriorScrollToChapter(\(id))",
            completionHandler: nil
        )
    }

    func nearest(to fraction: Double) -> Chapter? {
        guard !chapters.isEmpty else { return nil }
        return chapters.min { abs($0.fraction - fraction) < abs($1.fraction - fraction) }
    }
}
