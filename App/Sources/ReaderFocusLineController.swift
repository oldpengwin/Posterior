import Foundation
import Observation
import WebKit

/// Drives the native focus band from the article's real rendered text lines.
/// The band top always lands on a `getClientRects()` line box rather than an
/// estimated font-size multiple; if the next line is outside the viewport the
/// article scrolls it into the band instead of moving the band off-screen.
@MainActor
@Observable
final class ReaderFocusLineController {
    struct Line: Sendable {
        let top: CGFloat
        let height: CGFloat
    }

    @ObservationIgnored weak var webView: WKWebView?
    var bandTop: CGFloat = 140
    var lineHeight: CGFloat = 28

    func attach(_ webView: WKWebView) {
        self.webView = webView
    }

    func detach() {
        webView = nil
    }

    func sync() async {
        let lines = await fetchLines()
        guard !lines.isEmpty, let webView else { return }
        let height = webView.bounds.height
        let visible = lines.filter { $0.top >= 8 && $0.top + $0.height <= height - 8 }
        let candidate = visible.min {
            abs($0.top - bandTop) < abs($1.top - bandTop)
        } ?? lines.first
        if let candidate {
            bandTop = candidate.top
            lineHeight = candidate.height
        }
    }

    func step(_ delta: Int) async {
        let lines = await fetchLines()
        guard !lines.isEmpty, let webView else { return }
        let height = webView.bounds.height
        let target: Line?
        if delta > 0 {
            target = lines.first { $0.top > bandTop + 1 }
        } else {
            target = lines.last { $0.top < bandTop - 1 }
        }
        guard let target else { return }
        // Keep the band inside the reading viewport. If the actual next line
        // has to be more than a screen away, scroll the article so it lands
        // at the band's current position and remains the focused line.
        if target.top < 8 || target.top + target.height > height - 8 {
            webView.evaluateJavaScript(
                "window.scrollBy(0, \(target.top - bandTop))",
                completionHandler: nil
            )
            lineHeight = target.height
        } else {
            bandTop = target.top
            lineHeight = target.height
        }
    }

    private func fetchLines() async -> [Line] {
        guard let webView else { return [] }
        let raw = try? await webView.evaluateJavaScript("""
            window.posteriorFocusLines ? JSON.stringify(window.posteriorFocusLines()) : '[]'
        """)
        guard let json = raw as? String,
              let data = json.data(using: .utf8),
              let array = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            return []
        }
        return array.compactMap { item in
            guard let top = item["top"] as? NSNumber,
                  let height = item["height"] as? NSNumber else { return nil }
            return Line(top: CGFloat(truncating: top), height: CGFloat(truncating: height))
        }
    }
}
