import Foundation
import Observation
import SwiftUI

@MainActor
@Observable
final class AppEnvironment {
    static let shared = AppEnvironment()

    let api: LessWrongAPI
    let settings: SettingsStore
    let feed: FeedStore
    let storage: ReaderStorage
    let library: LibraryStore
    let drafts: DraftsStore

    var currentUser: LWUser?
    var isRestoringSession = true
    var isSigningIn = false
    var authError: String?
    var signOutNotice: String?
    var readerError: String?

    private let defaults: UserDefaults
    private var didBootstrap = false

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.settings = SettingsStore(defaults: defaults)
        let api = LessWrongAPI()
        let storage = ReaderStorage()
        self.api = api
        self.feed = FeedStore(api: api)
        self.storage = storage
        self.library = LibraryStore(storage: storage)
        self.drafts = DraftsStore(api: api, storage: storage)
    }

    var isSignedIn: Bool {
        currentUser != nil
    }

    func bootstrap() async {
        guard !didBootstrap else { return }
        didBootstrap = true
        isRestoringSession = true
        defer { isRestoringSession = false }

        do {
            try await storage.prepare()
            await library.load()
            readerError = nil
        } catch {
            if let error = error as? ReaderStorageError {
                readerError = error.userMessage
            } else {
                readerError = "The offline library could not be prepared."
            }
        }

        if let data = defaults.data(forKey: Keys.cachedUser) {
            if let cached = try? JSONDecoder().decode(LWUser.self, from: data) {
                currentUser = cached
            } else {
                defaults.removeObject(forKey: Keys.cachedUser)
            }
        }

        do {
            let hasToken = try await api.restoreToken()
            guard hasToken else { return }
            do {
                if let user = try await api.currentUser() {
                    currentUser = user
                    cache(user)
                } else {
                    try await api.forgetToken()
                    currentUser = nil
                    clearCachedUser()
                    await drafts.reset()
                }
            } catch APIError.unauthorized {
                try? await api.forgetToken()
                currentUser = nil
                clearCachedUser()
                await drafts.reset()
            } catch APIError.forbidden {
                currentUser = nil
                clearCachedUser()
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
            authError = "Enter your LessWrong email or username."
            return false
        }
        guard !password.isEmpty else {
            authError = "Enter your LessWrong password."
            return false
        }

        isSigningIn = true
        defer { isSigningIn = false }

        do {
            let user = try await api.signIn(username: trimmedUsername, password: password)
            currentUser = user
            cache(user)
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
            clearCachedUser()
            await drafts.reset()
            signOutNotice = remoteRevoked
                ? nil
                : "Signed out on this device. LessWrong could not be reached to revoke the session."
        } catch {
            authError = "The saved session could not be removed from this device."
        }
    }

    func clearAuthError() {
        authError = nil
    }

    private func cache(_ user: LWUser) {
        if let data = try? JSONEncoder().encode(user) {
            defaults.set(data, forKey: Keys.cachedUser)
        }
    }

    private func clearCachedUser() {
        defaults.removeObject(forKey: Keys.cachedUser)
    }

    private enum Keys {
        static let cachedUser = "cachedUser"
    }
}
