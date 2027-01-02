import Observation
import SwiftUI
import UIKit
import WebKit

@MainActor
@Observable
final class InAppBrowserModel {
    var pageTitle = ""
    var isLoading = true
    var canGoBack = false
    var canGoForward = false
    var errorMessage: String?

    @ObservationIgnored weak var webView: WKWebView?

    func reload() {
        errorMessage = nil
        webView?.reload()
    }

    func goBack() {
        webView?.goBack()
    }

    func goForward() {
        webView?.goForward()
    }
}

@MainActor
struct InAppBrowserView: View {
    @Environment(\.dismiss) private var dismiss

    let url: URL
    @State private var model = InAppBrowserModel()

    private var fallbackTitle: String {
        url.host ?? "Website"
    }

    var body: some View {
        NavigationStack {
            ZStack(alignment: .top) {
                InAppBrowserWebView(url: url, model: model) {
                    dismiss()
                }

                if model.isLoading {
                    ProgressView()
                        .controlSize(.small)
                        .padding(8)
                        .background(Color.lwPage, in: Circle())
                        .overlay {
                            Circle()
                                .strokeBorder(Color.lwTextSecondary.opacity(0.25), lineWidth: 0.5)
                        }
                        .padding(.top, 8)
                        .accessibilityLabel("Loading website")
                }

                if let errorMessage = model.errorMessage {
                    ContentUnavailableView {
                        Label("Couldn’t load this page", systemImage: "globe")
                    } description: {
                        Text(errorMessage)
                    } actions: {
                        Button("Try Again") {
                            model.reload()
                        }
                        .buttonStyle(.bordered)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.lwPage)
                }
            }
            .background(Color.lwPage.ignoresSafeArea())
            .navigationTitle(model.pageTitle.isEmpty ? fallbackTitle : model.pageTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        dismiss()
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "chevron.backward")
                            Text("Back to post")
                        }
                    }
                    .accessibilityLabel("Back to post")
                    .accessibilityIdentifier("browserBackToPost")
                }

                ToolbarItemGroup(placement: .bottomBar) {
                    Button {
                        model.goBack()
                    } label: {
                        Image(systemName: "chevron.backward")
                    }
                    .disabled(!model.canGoBack)
                    .accessibilityLabel("Back in website")

                    Button {
                        model.goForward()
                    } label: {
                        Image(systemName: "chevron.forward")
                    }
                    .disabled(!model.canGoForward)
                    .accessibilityLabel("Forward in website")

                    Spacer()

                    Button {
                        model.reload()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .accessibilityLabel("Reload website")
                }
            }
        }
    }
}

private struct InAppBrowserWebView: UIViewRepresentable {
    let url: URL
    let model: InAppBrowserModel
    let onSwipeBack: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(model: model, onSwipeBack: onSwipeBack)
    }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        configuration.mediaTypesRequiringUserActionForPlayback = .all

        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        // The left edge closes the browser back to the post. In-website
        // history stays available from the bottom bar's back/forward buttons.
        webView.allowsBackForwardNavigationGestures = false
        webView.scrollView.keyboardDismissMode = .onDrag
        webView.accessibilityIdentifier = "inAppBrowserWebView"
        webView.accessibilityLabel = "Website"
        context.coordinator.webView = webView
        context.coordinator.model.webView = webView
        context.coordinator.model.pageTitle = ""
        context.coordinator.model.isLoading = true
        context.coordinator.model.errorMessage = nil
        context.coordinator.onSwipeBack = onSwipeBack
        context.coordinator.installEdgeSwipe(on: webView)
        context.coordinator.load(url, in: webView)
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.model.webView = webView
        context.coordinator.onSwipeBack = onSwipeBack
    }

    static func dismantleUIView(_ uiView: WKWebView, coordinator: Coordinator) {
        uiView.stopLoading()
        coordinator.model.webView = nil
        coordinator.webView = nil
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        let model: InAppBrowserModel
        var onSwipeBack: (() -> Void)?
        weak var webView: WKWebView?

        init(model: InAppBrowserModel, onSwipeBack: (() -> Void)? = nil) {
            self.model = model
            self.onSwipeBack = onSwipeBack
        }

        func installEdgeSwipe(on webView: WKWebView) {
            let edgeSwipe = UIScreenEdgePanGestureRecognizer(
                target: self,
                action: #selector(handleEdgeSwipe(_:))
            )
            edgeSwipe.edges = .left
            webView.addGestureRecognizer(edgeSwipe)
        }

        @objc private func handleEdgeSwipe(_ gesture: UIScreenEdgePanGestureRecognizer) {
            guard gesture.state == .ended, let webView else { return }
            let translation = gesture.translation(in: webView)
            let velocity = gesture.velocity(in: webView)
            let distanceThreshold = max(60, min(160, webView.bounds.width * 0.25))
            guard translation.x > distanceThreshold || velocity.x > 600 else { return }
            onSwipeBack?()
        }

        func load(_ url: URL, in webView: WKWebView) {
            webView.load(URLRequest(url: url))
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
            let scheme = url.scheme?.lowercased() ?? ""

            if scheme == "about" {
                decisionHandler(.allow)
                return
            }
            if scheme == "http" || scheme == "https" {
                if navigationAction.targetFrame == nil {
                    decisionHandler(.cancel)
                    webView.load(URLRequest(url: url))
                    return
                }
                decisionHandler(.allow)
                return
            }
            if scheme == "mailto" {
                decisionHandler(.cancel)
                UIApplication.shared.open(url)
                return
            }
            decisionHandler(.cancel)
        }

        func webView(
            _ webView: WKWebView,
            createWebViewWith configuration: WKWebViewConfiguration,
            for navigationAction: WKNavigationAction,
            windowFeatures: WKWindowFeatures
        ) -> WKWebView? {
            if let url = navigationAction.request.url {
                webView.load(URLRequest(url: url))
            }
            return nil
        }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            model.isLoading = true
            model.errorMessage = nil
            updateNavigationState(webView)
        }

        func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
            updateNavigationState(webView)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            model.isLoading = false
            model.pageTitle = webView.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            updateNavigationState(webView)
        }

        func webView(
            _ webView: WKWebView,
            didFail navigation: WKNavigation!,
            withError error: Error
        ) {
            report(error, webView: webView)
        }

        func webView(
            _ webView: WKWebView,
            didFailProvisionalNavigation navigation: WKNavigation!,
            withError error: Error
        ) {
            report(error, webView: webView)
        }

        private func report(_ error: Error, webView: WKWebView) {
            if let urlError = error as? URLError, urlError.code == .cancelled { return }
            model.isLoading = false
            model.errorMessage = "The website couldn’t be reached. Check your connection and try again."
            updateNavigationState(webView)
        }

        private func updateNavigationState(_ webView: WKWebView) {
            model.canGoBack = webView.canGoBack
            model.canGoForward = webView.canGoForward
        }
    }
}
