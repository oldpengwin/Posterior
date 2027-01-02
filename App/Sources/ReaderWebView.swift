import Foundation
import SwiftUI
import WebKit

struct ReaderWebView: UIViewRepresentable {
    let pageURL: URL
    let readAccessURL: URL
    let requestID: UUID
    let backgroundColor: Color
    let readerFontSize: Double
    var vote: PostVoteState? = nil
    var voterSignedIn: Bool = false
    var isVoting: Bool = false
    var onVote: (VoteDirection) -> Void = { _ in }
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
        context.coordinator.readerFontSize = readerFontSize
        configuration.userContentController.add(context.coordinator, name: "posteriorVote")
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = UIColor(backgroundColor)
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.scrollView.keyboardDismissMode = .onDrag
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
        context.coordinator.vote = vote
        context.coordinator.voterSignedIn = voterSignedIn
        context.coordinator.isVoting = isVoting
        context.coordinator.onVote = onVote
        webView.scrollView.backgroundColor = UIColor(backgroundColor)
        if context.coordinator.requestID != requestID {
            context.coordinator.load(pageURL, requestID: requestID, in: webView, readAccessURL: readAccessURL)
        }
        if context.coordinator.didLoad {
            context.coordinator.applyReaderFontSize(to: webView)
            context.coordinator.applyVoteState(to: webView)
        }
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        var vote: PostVoteState?
        var voterSignedIn = false
        var isVoting = false
        var onVote: (VoteDirection) -> Void
        var onOpenURL: (URL) -> Void
        var onLoadFinished: () -> Void
        var onLoadFailed: () -> Void
        var requestID: UUID?
        var readerFontSize: Double = 19
        private var loadedPageURL: URL?
        private var navigationGate = ReaderNavigationGate()
        var didLoad = false
        private var lastAppliedScale: Double?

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
            lastAppliedScale = scale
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

        nonisolated func userContentController(
            _ userContentController: WKUserContentController,
            didReceive message: WKScriptMessage
        ) {
            guard message.name == "posteriorVote", let direction = message.body as? String else { return }
            Task { @MainActor [weak self] in
                guard let vote = VoteDirection(rawValue: direction) else { return }
                self?.onVote(vote)
            }
        }

        func load(_ pageURL: URL, requestID: UUID, in webView: WKWebView, readAccessURL: URL) {
            self.requestID = requestID
            self.loadedPageURL = pageURL
            didLoad = false
            lastAppliedScale = nil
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
            applyVoteState(to: webView)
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
