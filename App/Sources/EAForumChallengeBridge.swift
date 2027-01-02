import Foundation
import UIKit
import WebKit

/// The EA Forum's Vercel protection rejects plain URLSession requests with a
/// JavaScript security checkpoint. A real browser context can complete that
/// checkpoint, so this bridge keeps a hidden WKWebView on the EA origin and
/// sends GraphQL through `fetch` in that page. Direct URLSession is still
/// tried first; the bridge is only the challenge fallback.
@MainActor
final class EAForumChallengeBridge: NSObject {
    static let shared = EAForumChallengeBridge()

    struct GraphQLResponse: Sendable {
        let data: Data
        let statusCode: Int
    }

    static let maxResponseBytes = 8 * 1024 * 1024

    private let webView: WKWebView
    private var isPrepared = false
    private var preparationTask: Task<Void, Error>?
    private let homeURL = URL(string: "https://forum.effectivealtruism.org/")!

    private override init() {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true
        let web = WKWebView(
            frame: CGRect(x: -2, y: -2, width: 1, height: 1),
            configuration: configuration
        )
        web.isHidden = false
        web.alpha = 0.01
        web.isUserInteractionEnabled = false
        web.accessibilityElementsHidden = true
        self.webView = web
        super.init()
    }

    func graphQL(
        body: Data,
        loginToken: String?,
        canRetry: Bool = true
    ) async throws -> GraphQLResponse {
        try await prepare()
        let payload = String(decoding: body, as: UTF8.self)
        let result: Any
        do {
            result = try await webView.callAsyncJavaScript("""
                const headers = {
                    'Content-Type': 'application/json',
                    'Accept': 'application/json'
                };
                if (token) { headers.loginToken = token; }
                const controller = new AbortController();
                const timer = setTimeout(() => controller.abort(), 25000);
                try {
                    const response = await fetch('/graphql', {
                        method: 'POST',
                        credentials: 'include',
                        headers,
                        signal: controller.signal,
                        body: payload
                    });
                    const maximum = 8 * 1024 * 1024;
                    const reader = response.body && response.body.getReader ? response.body.getReader() : null;
                    if (!reader) {
                        return { status: response.status, text: await response.text(), oversized: false };
                    }
                    const chunks = [];
                    let received = 0;
                    while (true) {
                        const part = await reader.read();
                        if (part.done) { break; }
                        received += part.value.byteLength;
                        if (received > maximum) {
                            try { await reader.cancel(); } catch (_) {}
                            controller.abort();
                            return { status: response.status, text: '', oversized: true };
                        }
                        chunks.push(part.value);
                    }
                    const decoder = new TextDecoder();
                    let text = '';
                    for (const chunk of chunks) { text += decoder.decode(chunk, { stream: true }); }
                    text += decoder.decode();
                    return { status: response.status, text, oversized: false };
                } finally {
                    clearTimeout(timer);
                }
            """, arguments: ["payload": payload, "token": loginToken ?? ""], in: nil, contentWorld: .defaultClient)
        } catch {
            throw APIError.rateLimited
        }

        guard let object = result as? [String: Any],
              let status = object["status"] as? Int,
              let text = object["text"] as? String else {
            throw APIError.malformedResponse
        }
        if object["oversized"] as? Bool == true {
            throw APIError.responseTooLarge
        }
        let data = Data(text.utf8)
        guard data.count <= Self.maxResponseBytes else {
            throw APIError.responseTooLarge
        }
        if status == 429 || Self.isChallenge(status: status, text: text) {
            guard canRetry else { throw APIError.rateLimited }
            // The page's own fetch was challenged. Reload the origin once and
            // try the same fetch again; the checkpoint runs in this browser.
            isPrepared = false
            try await prepare()
            return try await graphQL(body: body, loginToken: loginToken, canRetry: false)
        }
        return GraphQLResponse(data: data, statusCode: status)
    }

    static func isChallenge(status: Int, text: String) -> Bool {
        if status == 429 { return true }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // A successful GraphQL response is JSON. Never inspect its prose for
        // challenge phrases: a post titled "Just a moment" is valid content.
        if trimmed.hasPrefix("{") {
            guard status != 200,
                  let data = trimmed.data(using: .utf8),
                  let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let error = object["error"] as? [String: Any],
                  let code = error["code"] as? String else {
                return false
            }
            return code.lowercased() == "challenge"
        }
        if trimmed.hasPrefix("[") || trimmed.hasPrefix("\"") { return false }
        guard status == 200 || status == 403 || status == 503 else { return false }
        let lower = trimmed.lowercased()
        return lower.contains("security checkpoint")
            || lower.contains("just a moment")
            || lower.contains("checking your browser")
            || lower.contains("enable javascript")
    }

    private func prepare() async throws {
        if isPrepared { return }
        if let preparationTask {
            try await preparationTask.value
            return
        }
        let task = Task { @MainActor in
            try await self.loadChallenge()
            self.isPrepared = true
        }
        preparationTask = task
        defer { preparationTask = nil }
        try await task.value
    }

    private func loadChallenge() async throws {
        attachToWindow()
        webView.load(URLRequest(url: homeURL))
        let deadline = Date().addingTimeInterval(90)
        while Date() < deadline {
            try Task.checkCancellation()
            try await Task.sleep(for: .milliseconds(500))
            let raw = try? await webView.evaluateJavaScript("""
                JSON.stringify({
                    title: document.title,
                    body: (document.body ? document.body.innerText : '').slice(0, 1200),
                    href: location.href,
                    ready: document.readyState
                })
            """)
            guard let json = raw as? String,
                  let data = json.data(using: .utf8),
                  let state = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let title = state["title"] as? String,
                  let body = state["body"] as? String else {
                continue
            }
            guard (state["ready"] as? String) == "complete" else { continue }
            let lower = (title + "\n" + body).lowercased()
            let challenged = lower.contains("security checkpoint")
                || lower.contains("just a moment")
                || lower.contains("checking your browser")
                || lower.contains("vercel")
                || lower.contains("enable javascript")
            if !challenged,
               title.contains("Effective Altruism Forum") || body.contains("Effective Altruism") {
                return
            }
        }
        throw APIError.rateLimited
    }

    private func attachToWindow() {
        guard webView.superview == nil else { return }
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let window = scenes.flatMap(\.windows).first(where: \.isKeyWindow)
            ?? scenes.first?.windows.first
        window?.insertSubview(webView, at: 0)
    }
}
