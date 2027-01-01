import SwiftUI
import WebKit

struct ReaderWebView: UIViewRepresentable {
    let pageURL: URL
    let readAccessURL: URL
    let requestID: UUID
    let backgroundColor: Color
    let onOpenURL: (URL) -> Void
    let onLoadFailed: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onOpenURL: onOpenURL, onLoadFailed: onLoadFailed)
    }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        configuration.mediaTypesRequiringUserActionForPlayback = .all

        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = UIColor(backgroundColor)
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.scrollView.keyboardDismissMode = .onDrag
        webView.allowsBackForwardNavigationGestures = false
        webView.accessibilityIdentifier = "readerWebView"
        webView.accessibilityLabel = "Article"
        context.coordinator.load(pageURL, requestID: requestID, in: webView, readAccessURL: readAccessURL)
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.onOpenURL = onOpenURL
        context.coordinator.onLoadFailed = onLoadFailed
        webView.scrollView.backgroundColor = UIColor(backgroundColor)
        if context.coordinator.requestID != requestID {
            context.coordinator.load(pageURL, requestID: requestID, in: webView, readAccessURL: readAccessURL)
        }
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate {
        var onOpenURL: (URL) -> Void
        var onLoadFailed: () -> Void
        var requestID: UUID?
        private var loadedPageURL: URL?

        init(onOpenURL: @escaping (URL) -> Void, onLoadFailed: @escaping () -> Void) {
            self.onOpenURL = onOpenURL
            self.onLoadFailed = onLoadFailed
        }

        func load(_ pageURL: URL, requestID: UUID, in webView: WKWebView, readAccessURL: URL) {
            self.requestID = requestID
            self.loadedPageURL = pageURL
            webView.loadFileURL(pageURL, allowingReadAccessTo: readAccessURL)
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
            didFail navigation: WKNavigation!,
            withError error: Error
        ) {
            report(error)
        }

        func webView(
            _ webView: WKWebView,
            didFailProvisionalNavigation navigation: WKNavigation!,
            withError error: Error
        ) {
            report(error)
        }

        private func openExternal(_ url: URL) {
            let scheme = url.scheme?.lowercased() ?? ""
            guard scheme == "http" || scheme == "https" || scheme == "mailto" else { return }
            onOpenURL(url)
        }

        private func report(_ error: Error) {
            if let urlError = error as? URLError, urlError.code == .cancelled { return }
            guard loadedPageURL != nil else { return }
            onLoadFailed()
        }
    }
}
