import Foundation
import Observation
import WebKit

/// Drives the native focus band from the article's real rendered text lines.
///
/// The JS returns line boxes in **document** coordinates. That lets the
/// controller move by pure arithmetic from the current scroll offset: it finds
/// the actual line under the band, snaps the band to that line first (so a
/// manual scroll never leaves the next tap working from a stale estimate), and
/// then selects the line immediately above/below. If that line is off-screen
/// it scrolls by the exact pixel distance between the two line starts.
@MainActor
@Observable
final class ReaderFocusLineController {
    struct Line: Sendable {
        let top: CGFloat
        let height: CGFloat
    }

    @ObservationIgnored weak var webView: WKWebView?
    @ObservationIgnored private var lines: [Line] = []

    var bandTop: CGFloat = 140
    var lineHeight: CGFloat = 28

    func attach(_ webView: WKWebView) {
        self.webView = webView
    }

    func detach() {
        webView = nil
        lines = []
    }

    /// Text reflow changes every line box; fetch again on the next action.
    func invalidate() {
        lines = []
    }

    /// Snap the initial/current band position onto a real line.
    func sync() async {
        guard let webView else { return }
        let lines = await fetchLines(force: true)
        guard !lines.isEmpty else { return }
        let scrollY = webView.scrollView.contentOffset.y
        let bandCenter = scrollY + bandTop + lineHeight / 2
        guard let current = line(nearestTo: bandCenter, in: lines) else { return }
        bandTop = current.top - scrollY
        lineHeight = current.height
    }

    /// Move exactly one rendered line. A manual scroll is absorbed by the
    /// snap first; the move itself is then one line from that snapped line.
    func step(_ delta: Int) async {
        guard let webView, delta != 0 else { return }
        let lines = await fetchLines(force: false)
        guard !lines.isEmpty else { return }

        let scrollY = webView.scrollView.contentOffset.y
        let viewportHeight = webView.bounds.height
        let bandCenter = scrollY + bandTop + lineHeight / 2
        guard let current = line(nearestTo: bandCenter, in: lines),
              let currentIndex = lines.firstIndex(where: { $0.top == current.top && $0.height == current.height }) else {
            return
        }

        // Snap first. This is also the recovery path after a manual scroll.
        let currentViewportTop = current.top - scrollY
        bandTop = currentViewportTop
        lineHeight = current.height

        let targetIndex = currentIndex + (delta > 0 ? 1 : -1)
        guard lines.indices.contains(targetIndex) else { return }
        let target = lines[targetIndex]
        let targetViewportTop = target.top - scrollY

        if targetViewportTop >= 0,
           targetViewportTop + target.height <= viewportHeight {
            bandTop = targetViewportTop
            lineHeight = target.height
        } else {
            // Scroll by the exact distance between the two line starts; the
            // target then occupies the band's current position.
            let distance = target.top - current.top
            webView.evaluateJavaScript(
                "window.scrollBy(0, \(distance))",
                completionHandler: nil
            )
            bandTop = currentViewportTop
            lineHeight = target.height
        }
    }

    private func line(nearestTo documentCenter: CGFloat, in lines: [Line]) -> Line? {
        lines.min { lhs, rhs in
            abs((lhs.top + lhs.height / 2) - documentCenter)
                < abs((rhs.top + rhs.height / 2) - documentCenter)
        }
    }

    private func fetchLines(force: Bool) async -> [Line] {
        if !force, !lines.isEmpty {
            return lines
        }
        guard let webView else { return [] }
        let raw = try? await webView.evaluateJavaScript("""
            window.posteriorFocusLines ? JSON.stringify(window.posteriorFocusLines()) : '[]'
        """)
        guard let json = raw as? String,
              let data = json.data(using: .utf8),
              let array = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            return []
        }
        let fetched = array.compactMap { item -> Line? in
            guard let top = item["top"] as? NSNumber,
                  let height = item["height"] as? NSNumber,
                  height.doubleValue > 0 else { return nil }
            return Line(top: CGFloat(truncating: top), height: CGFloat(truncating: height))
        }
        .sorted { $0.top < $1.top }
        lines = fetched
        return fetched
    }
}
