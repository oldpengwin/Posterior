import Foundation

enum AppUserAgent {
    /// The EA Forum is behind Vercel bot protection that answers a bare
    /// "Posterior/…" User-Agent with HTTP 429 "This request requires a
    /// challenge". A browser prefix keeps public reads working; the Posterior
    /// token and project URL remain visible for site operators.
    static let value = "Mozilla/5.0 Posterior/1.0 (iOS; +https://github.com/oldpengwin/Posterior)"
}
