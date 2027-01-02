import Foundation
import PosteriorCore
import SwiftUI
import UIKit
import WebKit

struct ReaderNoteMark: Equatable, Sendable {
    let id: UUID
    let anchor: PostNoteAnchor
}

struct ReaderWebView: UIViewRepresentable {
    let pageURL: URL
    let readAccessURL: URL
    let requestID: UUID
    let backgroundColor: Color
    let readerFontSize: Double
    var isDyslexiaEnabled = false
    var readerLineSpacing: Double = 1.65
    var focusLineController: ReaderFocusLineController? = nil
    var chapterController: ReaderChapterController? = nil
    var showsVerticalScrollIndicator = true
    var vote: PostVoteState? = nil
    var voterSignedIn: Bool = false
    var isVoting: Bool = false
    var onVote: (VoteDirection) -> Void = { _ in }
    var noteMarks: [ReaderNoteMark] = []
    var isNoteGestureEnabled = false
    var onEdgeNote: (PostNoteAnchor?) -> Void = { _ in }
    var onNoteSelected: (UUID) -> Void = { _ in }
    /// (vertical content offset, 0...1 reading progress).
    var onScroll: (CGFloat, CGFloat) -> Void = { _, _ in }
    let onOpenURL: (URL) -> Void
    let onLoadFinished: () -> Void
    let onLoadFailed: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(
            vote: vote,
            voterSignedIn: voterSignedIn,
            isVoting: isVoting,
            onVote: onVote,
            onOpenURL: onOpenURL,
            onLoadFinished: onLoadFinished,
            onLoadFailed: onLoadFailed
        )
    }

    func makeUIView(context: Context) -> WKWebView {
        #if DEBUG
        OpenLog.stage("web.make.start")
        #endif
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        configuration.mediaTypesRequiringUserActionForPlayback = .all

        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        context.coordinator.webView = webView
        context.coordinator.readerFontSize = readerFontSize
        context.coordinator.isDyslexiaEnabled = isDyslexiaEnabled
        context.coordinator.readerLineSpacing = readerLineSpacing
        context.coordinator.focusLineController = focusLineController
        focusLineController?.attach(webView)
        context.coordinator.chapterController = chapterController
        chapterController?.attach(webView)
        context.coordinator.noteMarks = noteMarks
        context.coordinator.isNoteGestureEnabled = isNoteGestureEnabled
        context.coordinator.onEdgeNote = onEdgeNote
        context.coordinator.onNoteSelected = onNoteSelected
        context.coordinator.onScroll = onScroll
        configuration.userContentController.add(context.coordinator, name: "posteriorVote")
        configuration.userContentController.add(context.coordinator, name: "posteriorNotes")

        let edgeGesture = UIScreenEdgePanGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handleEdgePan(_:))
        )
        edgeGesture.edges = .right
        edgeGesture.maximumNumberOfTouches = 1
        edgeGesture.cancelsTouchesInView = false
        edgeGesture.delaysTouchesBegan = false
        edgeGesture.delaysTouchesEnded = false
        edgeGesture.delegate = context.coordinator
        edgeGesture.isEnabled = isNoteGestureEnabled
        webView.addGestureRecognizer(edgeGesture)
        context.coordinator.edgeGestureRecognizer = edgeGesture

        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = UIColor(backgroundColor)
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.scrollView.keyboardDismissMode = .onDrag
        webView.scrollView.showsVerticalScrollIndicator = showsVerticalScrollIndicator
        context.coordinator.observeScroll()
        webView.allowsBackForwardNavigationGestures = false
        webView.accessibilityIdentifier = "readerWebView"
        webView.accessibilityLabel = "Article"
        #if DEBUG
        OpenLog.stage("web.make.beforeLoad")
        #endif
        context.coordinator.load(pageURL, requestID: requestID, in: webView, readAccessURL: readAccessURL)
        #if DEBUG
        OpenLog.stage("web.make.end")
        #endif
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        #if DEBUG
        OpenLog.stage("web.update")
        #endif
        context.coordinator.onOpenURL = onOpenURL
        context.coordinator.onLoadFinished = onLoadFinished
        context.coordinator.onLoadFailed = onLoadFailed
        context.coordinator.readerFontSize = readerFontSize
        context.coordinator.isDyslexiaEnabled = isDyslexiaEnabled
        context.coordinator.readerLineSpacing = readerLineSpacing
        context.coordinator.focusLineController = focusLineController
        focusLineController?.attach(webView)
        context.coordinator.chapterController = chapterController
        chapterController?.attach(webView)
        context.coordinator.vote = vote
        context.coordinator.voterSignedIn = voterSignedIn
        context.coordinator.isVoting = isVoting
        context.coordinator.onVote = onVote
        context.coordinator.noteMarks = noteMarks
        context.coordinator.isNoteGestureEnabled = isNoteGestureEnabled
        context.coordinator.edgeGestureRecognizer?.isEnabled = isNoteGestureEnabled
        context.coordinator.onEdgeNote = onEdgeNote
        context.coordinator.onNoteSelected = onNoteSelected
        context.coordinator.onScroll = onScroll
        webView.scrollView.backgroundColor = UIColor(backgroundColor)
        webView.scrollView.showsVerticalScrollIndicator = showsVerticalScrollIndicator
        if context.coordinator.requestID != requestID {
            context.coordinator.load(pageURL, requestID: requestID, in: webView, readAccessURL: readAccessURL)
        }
        if context.coordinator.didLoad {
            context.coordinator.applyReaderFontSize(to: webView)
            context.coordinator.applyReaderTypography(to: webView)
            context.coordinator.applyVoteState(to: webView)
            context.coordinator.applyNoteMarks(to: webView)
        }
    }

    static func dismantleUIView(_ uiView: WKWebView, coordinator: Coordinator) {
        uiView.stopLoading()
        let controller = uiView.configuration.userContentController
        controller.removeScriptMessageHandler(forName: "posteriorVote")
        controller.removeScriptMessageHandler(forName: "posteriorNotes")
        coordinator.focusLineController?.detach()
        coordinator.focusLineController = nil
        coordinator.chapterController?.detach()
        coordinator.chapterController = nil
        coordinator.teardown()
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler, UIGestureRecognizerDelegate {
        var vote: PostVoteState?
        var voterSignedIn = false
        var isVoting = false
        var onVote: (VoteDirection) -> Void
        var onOpenURL: (URL) -> Void
        var onLoadFinished: () -> Void
        var onLoadFailed: () -> Void
        var noteMarks: [ReaderNoteMark] = []
        var isNoteGestureEnabled = false
        var onEdgeNote: (PostNoteAnchor?) -> Void = { _ in }
        var onNoteSelected: (UUID) -> Void = { _ in }
        var onScroll: (CGFloat, CGFloat) -> Void = { _, _ in }
        weak var webView: WKWebView?
        private var scrollObservation: NSKeyValueObservation?
        weak var edgeGestureRecognizer: UIScreenEdgePanGestureRecognizer?
        var requestID: UUID?
        var readerFontSize: Double = 19
        var isDyslexiaEnabled = false
        var readerLineSpacing: Double = 1.65
        var focusLineController: ReaderFocusLineController?
        var chapterController: ReaderChapterController?
        private var loadedPageURL: URL?
        private var navigationGate = ReaderNavigationGate()
        var didLoad = false
        private var lastAppliedScale: Double?
        private var lastAppliedMarks: [ReaderNoteMark]?
        private var isCapturingAnchor = false

        init(
            vote: PostVoteState?,
            voterSignedIn: Bool,
            isVoting: Bool,
            onVote: @escaping (VoteDirection) -> Void,
            onOpenURL: @escaping (URL) -> Void,
            onLoadFinished: @escaping () -> Void,
            onLoadFailed: @escaping () -> Void
        ) {
            self.vote = vote
            self.voterSignedIn = voterSignedIn
            self.isVoting = isVoting
            self.onVote = onVote
            self.onOpenURL = onOpenURL
            self.onLoadFinished = onLoadFinished
            self.onLoadFailed = onLoadFailed
        }

        func applyReaderFontSize(to webView: WKWebView) {
            let scale = ReaderTemplate.readerScale(for: readerFontSize)
            guard lastAppliedScale != scale else { return }
            let script = "document.documentElement.style.setProperty('--reader-scale', '\(scale)')"
            webView.evaluateJavaScript(script, completionHandler: nil)
            // A font-size change reflows the article. The saved anchors stay
            // fixed; only their marker positions are recalculated.
            webView.evaluateJavaScript(
                "window.posteriorRefreshNoteMarks && window.posteriorRefreshNoteMarks();",
                completionHandler: nil
            )
            focusLineController?.invalidate()
            lastAppliedScale = scale
        }

        func applyReaderTypography(to webView: WKWebView) {
            let lineHeight = String(format: "%.3f", min(max(readerLineSpacing, 1.1), 2.6))
            let script = """
            document.documentElement.style.setProperty('--reader-line-height', '\(lineHeight)');
            document.body.classList.toggle('dyslexia', \(isDyslexiaEnabled ? "true" : "false"));
            window.posteriorRefreshNoteMarks && window.posteriorRefreshNoteMarks();
            """
            webView.evaluateJavaScript(script, completionHandler: nil)
            focusLineController?.invalidate()
        }

        func applyVoteState(to webView: WKWebView) {
            let score = vote?.scoreText ?? ""
            let direction = vote?.direction?.rawValue ?? ""
            let script = """
            if (window.posteriorApplyVote) {
              window.posteriorApplyVote('\(score)', '\(direction)', \(voterSignedIn ? "true" : "false"), \(isVoting ? "true" : "false"));
            }
            """
            webView.evaluateJavaScript(script, completionHandler: nil)
        }

        func observeScroll() {
            guard let scrollView = webView?.scrollView else { return }
            scrollObservation?.invalidate()
            scrollObservation = scrollView.observe(\.contentOffset, options: [.new]) { [weak self] _, change in
                guard let self, let offset = change.newValue?.y else { return }
                Task { @MainActor in
                    self.reportScroll(offset)
                }
            }
        }

        private func reportScroll(_ offset: CGFloat) {
            guard let scrollView = webView?.scrollView else { return }
            let viewport = scrollView.bounds.height
            let content = scrollView.contentSize.height
            let maxOffset = max(1, content - viewport)
            let progress = min(max(offset / maxOffset, 0), 1)
            onScroll(offset, progress)
        }

        func applyNoteMarks(to webView: WKWebView) {
            if lastAppliedMarks == noteMarks { return }
            lastAppliedMarks = noteMarks

            let payload = noteMarks.map { mark -> [String: Any] in
                [
                    "id": mark.id.uuidString,
                    "anchor": [
                        "blockIndex": mark.anchor.blockIndex,
                        "characterOffset": mark.anchor.characterOffset,
                        "snippet": mark.anchor.snippet,
                        "scrollFraction": mark.anchor.scrollFraction,
                    ],
                ]
            }
            guard JSONSerialization.isValidJSONObject(payload),
                  let data = try? JSONSerialization.data(withJSONObject: payload),
                  let json = String(data: data, encoding: .utf8) else {
                #if DEBUG
                OpenLog.stage("web.notes.payload.failed")
                #endif
                return
            }
            let script = "window.posteriorApplyNotes && window.posteriorApplyNotes(\(json));"
            webView.evaluateJavaScript(script, completionHandler: nil)
        }

        nonisolated func userContentController(
            _ userContentController: WKUserContentController,
            didReceive message: WKScriptMessage
        ) {
            if message.name == "posteriorVote", let direction = message.body as? String {
                Task { @MainActor [weak self] in
                    guard let vote = VoteDirection(rawValue: direction) else { return }
                    self?.onVote(vote)
                }
                return
            }
            if message.name == "posteriorNotes", let value = message.body as? String,
               let entryID = UUID(uuidString: value) {
                Task { @MainActor [weak self] in
                    self?.onNoteSelected(entryID)
                }
            }
        }

        func load(_ pageURL: URL, requestID: UUID, in webView: WKWebView, readAccessURL: URL) {
            self.requestID = requestID
            self.loadedPageURL = pageURL
            didLoad = false
            lastAppliedScale = nil
            lastAppliedMarks = nil
            isCapturingAnchor = false
            #if DEBUG
            OpenLog.stage("web.load exists=\(FileManager.default.fileExists(atPath: pageURL.path))")
            #endif
            if let navigation = webView.loadFileURL(pageURL, allowingReadAccessTo: readAccessURL) {
                navigationGate.begin(navigation)
            } else {
                navigationGate.reset()
            }
            #if DEBUG
            OpenLog.stage("web.load.returned")
            #endif
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
        ) {
            guard let url = navigationAction.request.url else {
                decisionHandler(.cancel)
                return
            }

            if let target = navigationAction.targetFrame, !target.isMainFrame {
                decisionHandler(.allow)
                return
            }
            if navigationAction.targetFrame == nil {
                decisionHandler(.cancel)
                openExternal(url)
                return
            }

            if url.isFileURL || url.scheme == "about" {
                decisionHandler(.allow)
                return
            }

            if navigationAction.navigationType == .linkActivated {
                decisionHandler(.cancel)
                openExternal(url)
                return
            }

            decisionHandler(.cancel)
        }

        func webView(
            _ webView: WKWebView,
            didFinish navigation: WKNavigation!
        ) {
            guard let navigation, navigationGate.finish(navigation) else { return }
            #if DEBUG
            OpenLog.stage("web.didFinish")
            #endif
            didLoad = true
            applyReaderFontSize(to: webView)
            applyReaderTypography(to: webView)
            applyVoteState(to: webView)
            applyNoteMarks(to: webView)
            if let focusLineController {
                Task { await focusLineController.sync() }
            }
            if let chapterController {
                Task { await chapterController.refresh() }
            }
            onLoadFinished()
        }

        func webView(
            _ webView: WKWebView,
            didFail navigation: WKNavigation!,
            withError error: Error
        ) {
            guard let navigation, navigationGate.finish(navigation) else { return }
            report(error)
        }

        func webView(
            _ webView: WKWebView,
            didFailProvisionalNavigation navigation: WKNavigation!,
            withError error: Error
        ) {
            guard let navigation, navigationGate.finish(navigation) else { return }
            report(error)
        }

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            #if DEBUG
            OpenLog.stage("web.terminated")
            #endif
            navigationGate.reset()
            guard loadedPageURL != nil else { return }
            onLoadFailed()
        }

        @objc fileprivate func handleEdgePan(_ recognizer: UIScreenEdgePanGestureRecognizer) {
            guard isNoteGestureEnabled, didLoad, recognizer.state == .ended else { return }
            let view = recognizer.view
            let width = view?.bounds.width ?? 0
            let threshold = max(56, min(120, width * 0.28))
            let translation = recognizer.translation(in: view)
            guard translation.x <= -threshold,
                  abs(translation.y) <= max(80, abs(translation.x) * 0.8) else { return }
            guard let webView else { return }
            captureReadingAnchor(from: webView)
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            true
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            isNoteGestureEnabled && didLoad
        }

        private func captureReadingAnchor(from webView: WKWebView) {
            guard !isCapturingAnchor else { return }
            isCapturingAnchor = true
            let script = "window.posteriorCaptureReadingAnchor ? window.posteriorCaptureReadingAnchor() : null"
            webView.evaluateJavaScript(script) { [weak self] result, _ in
                let json = result as? String
                Task { @MainActor [weak self] in
                    self?.finishAnchorCapture(json: json)
                }
            }
        }

        private func finishAnchorCapture(json: String?) {
            isCapturingAnchor = false
            guard let json,
                  let data = json.data(using: .utf8),
                  let anchor = try? JSONDecoder().decode(PostNoteAnchor.self, from: data) else {
                onEdgeNote(nil)
                return
            }
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            onEdgeNote(anchor)
        }

        func teardown() {
            scrollObservation?.invalidate()
            scrollObservation = nil
            edgeGestureRecognizer?.isEnabled = false
            if let edgeGestureRecognizer, let view = edgeGestureRecognizer.view {
                view.removeGestureRecognizer(edgeGestureRecognizer)
            }
            edgeGestureRecognizer = nil
            webView = nil
            isNoteGestureEnabled = false
            isCapturingAnchor = false
            onEdgeNote = { _ in }
            onNoteSelected = { _ in }
        }

        private func openExternal(_ url: URL) {
            let scheme = url.scheme?.lowercased() ?? ""
            guard scheme == "http" || scheme == "https" || scheme == "mailto" else { return }
            onOpenURL(url)
        }

        private func report(_ error: Error) {
            if let urlError = error as? URLError, urlError.code == .cancelled { return }
            guard loadedPageURL != nil else { return }
            #if DEBUG
            OpenLog.stage("web.fail \(error.localizedDescription)")
            #endif
            onLoadFailed()
        }
    }
}
