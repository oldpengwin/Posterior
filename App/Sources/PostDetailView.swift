import PosteriorCore
import SwiftUI

struct PostDetailView: View {
    @Environment(AppEnvironment.self) private var app
    @Environment(\.openURL) private var openURL

    let postID: String
    let initialPost: LWPost?

    @State private var document: ReaderDocument?
    @State private var pageURL: URL?
    @State private var pageRequestID = UUID()
    @State private var pageIsReady = false
    @State private var isLoading = true
    @State private var loadError: String?
    @State private var webViewFailed = false
    @State private var isSaving = false
    @State private var isVoting = false
    @State private var postVote: PostVoteState?
    @State private var showComments = false
    @State private var showNarration = false
    @State private var showRSVP = false
    @State private var showNoise = false
    @State private var detailAlert: DetailAlert?

    var body: some View {
        Group {
            if isLoading {
                ProgressView("Opening post")
                    .font(.subheadline)
                    .foregroundStyle(theme.textSecondary)
            } else if let loadError {
                ContentUnavailableView {
                    Label("Couldn’t open this post", systemImage: "doc.text")
                } description: {
                    Text(loadError)
                } actions: {
                    Button("Try Again") {
                        Task { await load() }
                    }
                    .buttonStyle(.bordered)
                }
            } else if webViewFailed {
                ContentUnavailableView {
                    Label("Couldn’t display this page", systemImage: "doc.text")
                } description: {
                    Text("The post was downloaded, but the reader could not render it.")
                } actions: {
                    Button("Try Again") {
                        webViewFailed = false
                        pageIsReady = false
                        pageRequestID = UUID()
                    }
                    .buttonStyle(.bordered)
                }
            } else if let pageURL {
                ZStack {
                    ReaderWebView(
                        pageURL: pageURL,
                        readAccessURL: app.storage.readerRoot,
                        requestID: pageRequestID,
                        backgroundColor: theme.page,
                        readerFontSize: app.settings.readerFontSize,
                        onOpenURL: { openURL($0) },
                        onLoadFinished: { pageIsReady = true },
                        onLoadFailed: { webViewFailed = true }
                    )
                    .background(theme.page)

                    if !pageIsReady {
                        VStack(spacing: 10) {
                            ProgressView()
                            Text("Loading article")
                                .font(.subheadline)
                                .foregroundStyle(theme.textSecondary)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(theme.page)
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("articleLoading")
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(theme.page.ignoresSafeArea())
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 0) {
                if document?.kind == .post, app.isSignedIn, let postVote {
                    PostVoteBar(
                        state: postVote,
                        isVoting: isVoting,
                        theme: theme
                    ) { direction in
                        Task { await vote(direction) }
                    }
                }
                if document != nil {
                    audioBar
                }
            }
        }
        .navigationTitle(document?.title ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if let document, document.kind == .post {
                    if isSaving {
                        ProgressView()
                            .controlSize(.small)
                    }
                    BookmarkMenu(
                        isSaved: isSaved,
                        isSaving: isSaving,
                        save: { retention in Task { await save(retention: retention) } },
                        remove: { Task { await removeSaved() } }
                    )
                    if let shareURL = document.sourceURL.flatMap(URL.init(string:)) {
                        ShareLink(item: shareURL) {
                            Image(systemName: "square.and.arrow.up")
                        }
                        .accessibilityLabel("Share post")
                    }
                    Button {
                        showComments = true
                    } label: {
                        Image(systemName: "bubble.right")
                    }
                    .accessibilityLabel("Comments")
                }
            }
        }
        .sheet(isPresented: $showComments) {
            NavigationStack {
                CommentsView(
                    postID: postID,
                    postTitle: document?.title ?? initialPost?.title ?? "this post",
                    sourceURL: document?.sourceURL,
                    forum: document?.forum ?? app.selectedForum
                )
            }
        }
        .fullScreenCover(isPresented: $showNarration) {
            NavigationStack {
                NarrationView()
            }
        }
        .fullScreenCover(isPresented: $showRSVP) {
            if let document {
                NavigationStack {
                    RSVPView(document: document)
                }
            }
        }
        .sheet(isPresented: $showNoise) {
            NavigationStack {
                NoiseSheet()
            }
        }
        .task(id: postID) {
            await load()
        }
        .onChange(of: app.currentUser?.id) { _, _ in
            resetVoteForAccountChange()
        }
        .onDisappear {
            if let pageURL {
                Task { @MainActor in
                    do {
                        try await app.storage.removePage(at: pageURL)
                    } catch {
                        app.library.notePageCleanupFailure()
                    }
                }
            }
        }
        .alert(item: $detailAlert) { alert in
            Alert(
                title: Text(alert.title),
                message: Text(alert.message),
                dismissButton: .default(Text("OK"))
            )
        }
    }

    private var savedArticle: OfflineArticle? {
        guard let article = app.library.article(for: postID), !article.isExpired() else { return nil }
        return article
    }

    private var isSaved: Bool {
        savedArticle != nil
    }

    private var theme: ForumTheme {
        document?.forum.theme ?? app.selectedForum.theme
    }

    private var audioBar: some View {
        HStack(spacing: 0) {
            Button {
                guard let document else { return }
                app.noise.stop()
                app.narration.open(document: document, startPlaying: true)
                showNarration = true
            } label: {
                Label("Listen", systemImage: "play.circle")
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .accessibilityLabel("Listen to this post")

            Button {
                if app.narration.isSpeaking {
                    app.narration.pause()
                }
                showRSVP = true
            } label: {
                Label("RSVP", systemImage: "text.alignleft")
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .accessibilityLabel("Read with RSVP")

            Button {
                showNoise = true
            } label: {
                Label("Noise", systemImage: "waveform")
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .accessibilityLabel("Reading noise")
        }
        .font(.footnote.weight(.semibold))
        .foregroundStyle(theme.primary)
        .buttonStyle(.borderless)
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
        .background(theme.paper)
        .overlay(alignment: .top) {
            Rectangle().fill(theme.hairline).frame(height: 0.5)
        }
    }

    private func load() async {
        #if DEBUG
        OpenLog.stage("load.start \(postID)")
        #endif
        if let previousPage = pageURL {
            do {
                try await app.storage.removePage(at: previousPage)
            } catch {
                detailAlert = DetailAlert(
                    title: "Couldn’t clean up the reader page",
                    message: "A previous temporary reader page could not be removed."
                )
            }
        }

        isLoading = true
        loadError = nil
        webViewFailed = false
        pageIsReady = false
        document = nil
        postVote = nil
        pageURL = nil

        do {
            if let saved = savedArticle {
                #if DEBUG
                OpenLog.stage("load.saved")
                #endif
                if saved.kind == .post, saved.sourceForum != app.selectedForum {
                    await app.selectForum(saved.sourceForum)
                }
                let stored = try await app.library.document(
                    for: saved,
                    forum: saved.kind == .epub ? app.selectedForum : nil
                )
                if let initialPost, initialPost.id == stored.id {
                    postVote = PostVoteState(post: initialPost)
                } else {
                    postVote = PostVoteState(scoreText: stored.scoreText, currentUserVote: nil)
                }
                #if DEBUG
                OpenLog.stage("load.saved.materialize.begin")
                #endif
                let page = try await app.storage.materializePage(
                    for: stored,
                    readerFontSize: app.settings.readerFontSize
                )
                #if DEBUG
                OpenLog.stage("load.saved.materialize.end")
                #endif
                document = stored
                pageURL = page
                pageRequestID = UUID()
                refreshVoteStateIfNeeded()
                #if DEBUG
                OpenLog.stage("load.saved.finish")
                #endif
                isLoading = false
                return
            }

            if app.library.article(for: postID) != nil {
                await app.library.pruneExpired()
            }

            let post: LWPost
            let rawHTML: String
            var usedCachedPost = false
            #if DEBUG
            OpenLog.stage("load.fetch.begin")
            #endif
            if let initialPost, let html = initialPost.contents?.html {
                post = initialPost
                rawHTML = html
                usedCachedPost = true
            } else {
                post = try await app.api.post(id: postID)
                rawHTML = post.contents?.html ?? ""
            }
            postVote = PostVoteState(post: post)
            #if DEBUG
            OpenLog.stage("load.fetch.end html=\(rawHTML.count)")
            OpenLog.stage("load.sanitize.begin")
            #endif

            let content = try await Task.detached(priority: .userInitiated) {
                try HTMLProcessor.sanitizeAndExtract(rawHTML)
            }.value
            #if DEBUG
            OpenLog.stage("load.sanitize.end")
            OpenLog.stage("load.materialize.begin")
            #endif
            let readerDocument = ReaderDocument.post(post, content: content, forum: app.selectedForum)
            let page = try await app.storage.materializePage(
                for: readerDocument,
                readerFontSize: app.settings.readerFontSize
            )
            #if DEBUG
            OpenLog.stage("load.materialize.end")
            #endif
            document = readerDocument
            pageURL = page
            pageRequestID = UUID()
            if usedCachedPost {
                refreshVoteStateIfNeeded()
            }
            #if DEBUG
            OpenLog.stage("load.state.set")
            #endif
        } catch APIError.unauthorized {
            loadError = APIError.unauthorized.userMessage
        } catch let error as APIError {
            loadError = error.userMessage
        } catch let error as ReaderStorageError {
            loadError = error.userMessage
        } catch is ReaderCompressionError {
            loadError = "The saved copy could not be read."
        } catch is HTMLProcessorError {
            loadError = "This post could not be prepared for reading."
        } catch {
            loadError = "Couldn’t open this post. Try again."
        }
        #if DEBUG
        OpenLog.stage("load.finish error=\(loadError ?? "none")")
        #endif
        isLoading = false
    }

    private func save(retention: RetentionPeriod) async {
        guard let document else { return }
        isSaving = true
        defer { isSaving = false }

        let succeeded = await app.library.save(document: document, retention: retention)
        if !succeeded {
            detailAlert = DetailAlert(
                title: "Couldn’t save offline",
                message: app.library.errorMessage ?? "The offline copy could not be created."
            )
        }
    }

    private func removeSaved() async {
        isSaving = true
        defer { isSaving = false }

        let succeeded = await app.library.remove(id: postID)
        if !succeeded {
            detailAlert = DetailAlert(
                title: "Couldn’t remove the offline copy",
                message: app.library.errorMessage ?? "The saved copy could not be removed."
            )
        }
    }

    private func refreshVoteStateIfNeeded() {
        guard app.isSignedIn,
              document?.kind == .post,
              !isVoting,
              let expected = postVote,
              let id = document?.id else { return }
        Task {
            await applyFreshVoteState(id: id, expected: expected)
        }
    }

    /// Account switches can happen while a post stays in the navigation stack.
    /// Drop the previous account's active arrow before asking the server for the
    /// new account's state, and disable votes until that answer lands.
    private func resetVoteForAccountChange() {
        guard let current = postVote else { return }
        let cleared = PostVoteState(score: current.score, currentUserVote: nil)
        postVote = cleared
        guard app.isSignedIn, document?.kind == .post, let id = document?.id else { return }
        isVoting = true
        Task {
            defer { isVoting = false }
            await applyFreshVoteState(id: id, expected: cleared)
        }
    }

    private func applyFreshVoteState(id: String, expected: PostVoteState) async {
        do {
            let fresh = try await app.api.postVoteState(id: id)
            guard document?.id == id, postVote == expected else { return }
            postVote = fresh
        } catch {
            #if DEBUG
            OpenLog.stage("vote.refresh.failed \(postID)")
            #endif
        }
    }

    private func vote(_ direction: VoteDirection) async {
        guard let current = postVote, let document, !isVoting else { return }
        isVoting = true
        defer { isVoting = false }

        do {
            postVote = try await app.api.votePost(
                id: document.id,
                direction: direction,
                currentVote: current.currentUserVote
            )
        } catch APIError.unauthorized {
            detailAlert = DetailAlert(
                title: "Sign in to vote",
                message: APIError.unauthorized.userMessage
            )
        } catch let error as APIError {
            detailAlert = DetailAlert(
                title: "Couldn’t vote",
                message: error.userMessage
            )
        } catch {
            detailAlert = DetailAlert(
                title: "Couldn’t vote",
                message: "The vote could not be saved."
            )
        }
    }
}

private struct DetailAlert: Identifiable {
    let id = UUID()
    let title: String
    let message: String
}

private struct BookmarkMenu: View {
    let isSaved: Bool
    let isSaving: Bool
    let save: (RetentionPeriod) -> Void
    let remove: () -> Void

    var body: some View {
        Group {
            if isSaved {
                Button {
                    remove()
                } label: {
                    Image(systemName: "bookmark.fill")
                }
                .accessibilityLabel("Remove offline copy")
            } else {
                Menu {
                    ForEach(RetentionPeriod.allCases) { period in
                        Button("Save for \(period.days) Days") {
                            save(period)
                        }
                    }
                } label: {
                    Image(systemName: "bookmark")
                }
                .accessibilityLabel("Save for offline reading")
            }
        }
        .disabled(isSaving)
    }
}
