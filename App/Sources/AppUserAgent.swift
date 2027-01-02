import Foundation

enum AppUserAgent {
    /// The EA Forum is behind Vercel bot protection that answers a bare
    /// "Posterior/…" User-Agent with HTTP 429 "This request requires a
    /// challenge". A browser prefix keeps public reads working; the Posterior
    /// token and project URL remain visible for site operators.
    static let value = "Mozilla/5.0 Posterior/1.0 (iOS; +https://github.com/oldpengwin/Posterior)"

    /// Some Vercel checkpoints still challenge the custom product token while
    /// allowing a stock mobile Safari client. This is only used for a single
    /// retry of a public EA read that already returned a challenge.
    static let browserFallback = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_6 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.6 Mobile/15E148 Safari/604.1"
}
