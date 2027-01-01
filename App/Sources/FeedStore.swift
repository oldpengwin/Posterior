import Foundation
import PosteriorCore
import Observation

@MainActor
@Observable
final class FeedStore {
    let api: ForumAPI

    var mode: FeedMode = .recommended
    var posts: [LWPost] = []
    var isLoading = false
    var errorMessage: String?
    var hasLoaded = false

    private var loadedMode: FeedMode?
    private var generation = 0

    init(api: ForumAPI) {
        self.api = api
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
        isLoading = true
        errorMessage = nil

        let limit: Int
        switch requestedMode {
        case .recommended: limit = 80
        case .recent: limit = 50
        case .top: limit = 50
        }

        do {
            let fetched = try await api.posts(view: requestedMode.apiView, limit: limit, offset: 0)
            guard currentGeneration == generation, mode == requestedMode else { return }
            var results = fetched.filter { $0.draft != true }
            let now = Date()
            switch requestedMode {
            case .recommended:
                results = HotRanking.ranked(
                    results,
                    now: now,
                    baseScore: { $0.baseScore ?? 0 },
                    postedAt: { $0.postedAt ?? .distantPast }
                )
            case .recent:
                results.sort { ($0.postedAt ?? .distantPast) > ($1.postedAt ?? .distantPast) }
            case .top:
                results.sort { ($0.baseScore ?? 0) > ($1.baseScore ?? 0) }
            }
            posts = results
            hasLoaded = true
            loadedMode = requestedMode
        } catch APIError.cancelled {
            // The picker replaced this request; a newer task owns the result.
        } catch let error as APIError {
            guard currentGeneration == generation, mode == requestedMode else { return }
            errorMessage = error.userMessage
        } catch {
            guard currentGeneration == generation, mode == requestedMode else { return }
            errorMessage = "Couldn’t load the feed. Try again."
        }

        if currentGeneration == generation {
            isLoading = false
        }
    }
}
