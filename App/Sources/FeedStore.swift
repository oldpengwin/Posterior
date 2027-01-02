import Foundation
import PosteriorCore
import Observation

@MainActor
@Observable
final class FeedStore {
    let api: ForumAPI
    let storage: ReaderStorage

    var forum: Forum
    var mode: FeedMode = .recommended
    var posts: [LWPost] = []
    var isLoading = false
    var errorMessage: String?
    var hasLoaded = false

    private var loadedMode: FeedMode?
    private var generation = 0

    init(api: ForumAPI, storage: ReaderStorage, forum: Forum) {
        self.api = api
        self.storage = storage
        self.forum = forum
    }

    func loadIfNeeded() async {
        if hasLoaded, loadedMode == mode { return }
        await load(mode: mode)
    }

    func refresh() async {
        await load(mode: mode)
    }

    func reset() {
        generation += 1
        posts = []
        hasLoaded = false
        loadedMode = nil
        isLoading = false
        errorMessage = nil
    }

    func load(mode requestedMode: FeedMode) async {
        generation += 1
        let currentGeneration = generation
        let requestForum = forum
        isLoading = true
        errorMessage = nil

        let limit: Int
        switch requestedMode {
        case .recommended: limit = 80
        case .recent: limit = 50
        case .top: limit = 50
        }

        do {
            let fetched: [LWPost]
            let usedRSS: Bool
            if requestForum == .eaForum,
               let rss = try? await api.eaForumRSSPosts(),
               !rss.isEmpty {
                // The EA GraphQL endpoint is protected by a Vercel challenge
                // that even the browser-context bridge cannot reliably clear.
                // Its public RSS document is not challenged and carries the
                // full post HTML, so use it as the EA feed source.
                fetched = rss
                usedRSS = true
            } else {
                fetched = try await api.posts(view: requestedMode.apiView, limit: limit, offset: 0)
                usedRSS = false
            }
            guard currentGeneration == generation, mode == requestedMode, forum == requestForum else { return }
            var results = fetched.filter { $0.draft != true }
            let now = Date()
            if requestForum == .eaForum, usedRSS {
                // RSS is a recent feed, not a scored frontpage. Keep its order.
                results.sort { ($0.postedAt ?? .distantPast) > ($1.postedAt ?? .distantPast) }
                errorMessage = "Showing the EA Forum’s public recent feed."
            } else {
                switch requestedMode {
                case .recommended:
                    results = HotRanking.ranked(
                        results,
                        now: now,
                        baseScore: { $0.baseScore ?? 0 },
                        postedAt: { $0.postedAt ?? .distantPast },
                        frontpageDate: { $0.frontpageDate },
                        curatedDate: { $0.curatedDate }
                    )
                case .recent:
                    results.sort { ($0.postedAt ?? .distantPast) > ($1.postedAt ?? .distantPast) }
                case .top:
                    results.sort { ($0.baseScore ?? 0) > ($1.baseScore ?? 0) }
                }
            }
            posts = results
            hasLoaded = true
            loadedMode = requestedMode
            try? await storage.saveFeedCache(
                mode: requestedMode.rawValue,
                forum: requestForum,
                posts: results
            )
        } catch APIError.cancelled {
            // The picker replaced this request; a newer task owns the result.
        } catch let error as APIError {
            guard currentGeneration == generation, mode == requestedMode, forum == requestForum else { return }
            await loadCachedFeed(
                for: requestedMode,
                fallback: error.userMessage,
                generation: currentGeneration,
                forum: requestForum
            )
        } catch {
            guard currentGeneration == generation, mode == requestedMode, forum == requestForum else { return }
            await loadCachedFeed(
                for: requestedMode,
                fallback: "Couldn’t load the feed. Try again.",
                generation: currentGeneration,
                forum: requestForum
            )
        }

        if currentGeneration == generation {
            isLoading = false
        }
    }

    private func loadCachedFeed(
        for requestedMode: FeedMode,
        fallback: String,
        generation: Int,
        forum: Forum
    ) async {
        let cached = try? await storage.loadFeedCache(
            mode: requestedMode.rawValue,
            forum: forum
        )
        // The cache read is another suspension point. A picker/forum switch can
        // land while it runs; never publish the old feed after that.
        guard generation == self.generation, mode == requestedMode, self.forum == forum else {
            return
        }
        if let cached, !cached.isEmpty {
            posts = cached
            hasLoaded = true
            loadedMode = requestedMode
            errorMessage = "Showing the saved feed. \(fallback)"
        } else {
            posts = []
            errorMessage = fallback
        }
    }
}
