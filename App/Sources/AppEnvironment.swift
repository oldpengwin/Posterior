import Foundation
import Observation
import SwiftUI

@MainActor
@Observable
final class AppEnvironment {
    static let shared = AppEnvironment()

    let api: ForumAPI
    let settings: SettingsStore
    let feed: FeedStore
    let storage: ReaderStorage
    let library: LibraryStore
    let drafts: DraftsStore
    let notes: NotesStore
    let narration: NarrationController
    let noise: NoiseController

    var selectedForum: Forum
    var currentUser: LWUser?
    var isRestoringSession = true
    var isSigningIn = false
    var isSwitchingForum = false
    var isPostDetailVisible = false
    var authError: String?
    @ObservationIgnored private var pendingForum: Forum?
    var signOutNotice: String?
    var readerError: String?

    private let defaults: UserDefaults
    private var didBootstrap = false

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let settings = SettingsStore(defaults: defaults)
        self.settings = settings
        let forum = Forum(rawValue: defaults.string(forKey: Keys.selectedForum) ?? "") ?? .lessWrong
        self.selectedForum = forum
        let api = ForumAPI(forum: forum)
        let storage = ReaderStorage()
        self.api = api
        self.feed = FeedStore(api: api, storage: storage, forum: forum)
        self.storage = storage
        self.library = LibraryStore(storage: storage)
        self.drafts = DraftsStore(api: api, storage: storage, forum: forum)
        self.notes = NotesStore(storage: storage)
        self.narration = NarrationController(settings: settings)
        self.noise = NoiseController(settings: settings)
    }

    var isSignedIn: Bool {
        currentUser != nil
    }

    func backgroundCleanup() async {
        do {
            try await storage.prepare()
        } catch {
            // The next foreground launch reports a damaged reader asset set.
        }
        await library.load()
        await library.pruneExpired()
    }

    func selectForum(_ forum: Forum) async {
        guard forum != selectedForum else { return }

        // The newest tap wins. Publish the selected brand immediately and let
        // an in-flight switch finish; its loop will then pick up this target.
        selectedForum = forum
        defaults.set(forum.rawValue, forKey: Keys.selectedForum)
        feed.forum = forum
        feed.reset()
        currentUser = nil
        authError = nil
        signOutNotice = nil

        if let data = defaults.data(forKey: cacheKey(forum)),
           let cached = try? JSONDecoder().decode(LWUser.self, from: data) {
            currentUser = cached
        }

        if isSwitchingForum {
            pendingForum = forum
            return
        }

        isSwitchingForum = true
        isRestoringSession = true
        defer {
            isSwitchingForum = false
            isRestoringSession = false
        }

        var target = forum
        while true {
            await switchForum(target)
            if let next = pendingForum, next != target {
                pendingForum = nil
                target = next
                continue
            }
            pendingForum = nil

            await drafts.load(authenticated: currentUser != nil)

            // A tap during draft loading already changed selectedForum and
            // feed.forum while the API actor is still on `target`. Loading the
            // feed now would fetch target's posts and publish them under the
            // new forum. Switch first; only issue the feed request once the API
            // and the selected forum agree.
            if let next = pendingForum, next != target {
                pendingForum = nil
                target = next
                continue
            }
            pendingForum = nil

            await feed.load(mode: feed.mode)

            // A tap that lands while the feed request is in flight is safe for
            // FeedStore (reset bumps its generation) but still needs the network
            // switch, which only this loop performs.
            if let next = pendingForum, next != target {
                pendingForum = nil
                target = next
                continue
            }
            pendingForum = nil
            break
        }
    }

    private func switchForum(_ forum: Forum) async {
        do {
            let hasToken = try await api.setForum(forum)
            await drafts.switchForum(forum)
            guard forum == selectedForum else { return }
            if hasToken {
                do {
                    if let user = try await api.currentUser() {
                        guard forum == selectedForum else { return }
                        currentUser = user
                        cache(user, forum: forum)
                    } else {
                        try await api.forgetToken()
                        guard forum == selectedForum else { return }
                        currentUser = nil
                        clearCachedUser(forum)
                    }
                } catch APIError.unauthorized {
                    try? await api.forgetToken()
                    guard forum == selectedForum else { return }
                    currentUser = nil
                    clearCachedUser(forum)
                } catch APIError.forbidden {
                    guard forum == selectedForum else { return }
                    currentUser = nil
                    clearCachedUser(forum)
                } catch {
                    // Keep the cached identity when the device is offline.
                }
            } else {
                guard forum == selectedForum else { return }
                currentUser = nil
                clearCachedUser(forum)
            }
        } catch {
            guard forum == selectedForum else { return }
            authError = APIError.keychain.userMessage
        }
    }

    func bootstrap() async {
        #if DEBUG
        OpenLog.stage("bootstrap.start")
        #endif
        guard !didBootstrap else { return }
        didBootstrap = true
        isRestoringSession = true
        defer {
            #if DEBUG
            OpenLog.stage("bootstrap.end")
            #endif
            isRestoringSession = false
        }

        do {
            #if DEBUG
            OpenLog.stage("bootstrap.prepare.begin")
            #endif
            try await storage.prepare()
            #if DEBUG
            OpenLog.stage("bootstrap.prepare.end")
            #endif
            await library.load()
            #if DEBUG
            OpenLog.stage("bootstrap.library.end")
            #endif
            readerError = nil
        } catch {
            if let error = error as? ReaderStorageError {
                readerError = error.userMessage
            } else {
                readerError = "The offline library could not be prepared."
            }
        }

        if let data = defaults.data(forKey: cacheKey(selectedForum)) {
            if let cached = try? JSONDecoder().decode(LWUser.self, from: data) {
                currentUser = cached
            } else {
                defaults.removeObject(forKey: cacheKey(selectedForum))
            }
        }

        do {
            #if DEBUG
            OpenLog.stage("bootstrap.restoreToken.begin")
            #endif
            let hasToken = try await api.restoreToken()
            #if DEBUG
            OpenLog.stage("bootstrap.restoreToken.end hasToken=\(hasToken)")
            #endif
            guard hasToken else {
                currentUser = nil
                clearCachedUser(selectedForum)
                return
            }
            do {
                if let user = try await api.currentUser() {
                    currentUser = user
                    cache(user, forum: selectedForum)
                } else {
                    try await api.forgetToken()
                    currentUser = nil
                    clearCachedUser(selectedForum)
                    await drafts.reset()
                }
            } catch APIError.unauthorized {
                try? await api.forgetToken()
                currentUser = nil
                clearCachedUser(selectedForum)
                await drafts.reset()
            } catch APIError.forbidden {
                currentUser = nil
                clearCachedUser(selectedForum)
                await drafts.reset()
            } catch {
                // Keep the cached identity when the device is offline. The next
                // successful refresh replaces it; no server data is involved.
            }
        } catch {
            authError = APIError.keychain.userMessage
        }
    }

    @discardableResult
    func signIn(username: String, password: String) async -> Bool {
        let trimmedUsername = username.trimmingCharacters(in: .whitespacesAndNewlines)
        authError = nil
        signOutNotice = nil

        guard !trimmedUsername.isEmpty else {
            authError = "Enter your \(selectedForum.accountName) email or username."
            return false
        }
        guard !password.isEmpty else {
            authError = "Enter your \(selectedForum.accountName) password."
            return false
        }

        isSigningIn = true
        defer { isSigningIn = false }

        do {
            let user = try await api.signIn(username: trimmedUsername, password: password)
            currentUser = user
            cache(user, forum: selectedForum)
            await drafts.load(authenticated: true)
            return true
        } catch let error as APIError {
            switch error {
            case .unauthorized, .validation:
                authError = "Those credentials were not accepted. Check your email or username and password."
            case .offline:
                authError = error.userMessage
            default:
                authError = error.userMessage
            }
            return false
        } catch {
            authError = "Sign-in failed. Try again."
            return false
        }
    }

    func signOut() async {
        authError = nil
        do {
            let remoteRevoked = try await api.signOut()
            currentUser = nil
            clearCachedUser(selectedForum)
            await drafts.reset()
            signOutNotice = remoteRevoked
                ? nil
                : "Signed out on this device. \(selectedForum.accountName) could not be reached to revoke the session."
        } catch {
            authError = "The saved session could not be removed from this device."
        }
    }

    func clearAuthError() {
        authError = nil
    }

    private func cacheKey(_ forum: Forum) -> String {
        "cachedUser.\(forum.rawValue)"
    }

    private func cache(_ user: LWUser, forum: Forum) {
        if let data = try? JSONEncoder().encode(user) {
            defaults.set(data, forKey: cacheKey(forum))
        }
    }

    private func clearCachedUser(_ forum: Forum) {
        defaults.removeObject(forKey: cacheKey(forum))
    }

    private enum Keys {
        static let selectedForum = "selectedForum"
    }
}
