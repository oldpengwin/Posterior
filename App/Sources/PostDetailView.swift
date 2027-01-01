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
    @State private var isLoading = true
    @State private var loadError: String?
    @State private var webViewFailed = false
    @State private var isSaving = false
    @State private var showComments = false
    @State private var detailAlert: DetailAlert?

    var body: some View {
        Group {
            if isLoading {
                ProgressView("Opening post")
                    .font(.subheadline)
                    .foregroundStyle(Color.lwTextSecondary)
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
                        pageRequestID = UUID()
                    }
                    .buttonStyle(.bordered)
                }
            } else if let pageURL {
                ReaderWebView(
                    pageURL: pageURL,
                    readAccessURL: app.storage.readerRoot,
                    requestID: pageRequestID,
                    onOpenURL: { openURL($0) },
                    onLoadFailed: { webViewFailed = true }
                )
                .background(Color.lwPage)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.lwPage.ignoresSafeArea())
        .navigationTitle(document?.title ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if document != nil {
                    if isSaving {
                        ProgressView()
                            .controlSize(.small)
                    }
                    BookmarkMenu(
                        isSaved: isSaved,
                        isSaving: isSaving,
                        save: { retention in Task { await save(retention: retention) } },
                        renew: { retention in Task { await renew(retention: retention) } }
                    )
                    if let shareURL = document.flatMap({ $0.sourceURL }).flatMap(URL.init(string:)) {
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
        .task(id: postID) {
            await load()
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

    private func load() async {
        isLoading = true
        loadError = nil
        webViewFailed = false
        document = nil
        pageURL = nil

        do {
            if let saved = savedArticle {
                if saved.sourceForum != app.selectedForum {
                    await app.selectForum(saved.sourceForum)
                }
                let stored = try await app.library.document(for: saved)
                let page = try await app.storage.materializePage(for: stored)
                document = stored
                pageURL = page
                pageRequestID = UUID()
                isLoading = false
                return
            }

            if app.library.article(for: postID) != nil {
                await app.library.pruneExpired()
            }

            let post: LWPost
            let rawHTML: String
            if let initialPost, let html = initialPost.contents?.html {
                post = initialPost
                rawHTML = html
            } else {
                post = try await app.api.post(id: postID)
                rawHTML = post.contents?.html ?? ""
            }

            let content = try HTMLProcessor.sanitizeAndExtract(rawHTML)
            let readerDocument = ReaderDocument.post(post, content: content, forum: app.selectedForum)
            let page = try await app.storage.materializePage(for: readerDocument)
            document = readerDocument
            pageURL = page
            pageRequestID = UUID()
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
        isLoading = false
    }

    private func save(retention: RetentionPeriod) async {
        guard let document else { return }
        isSaving = true
        defer { isSaving = false }

        let succeeded = await app.library.save(document: document, retention: retention)
        if succeeded {
            if let warning = app.library.saveWarning {
                detailAlert = DetailAlert(
                    title: "Saved for \(retention.days) days",
                    message: warning
                )
            }
        } else {
            detailAlert = DetailAlert(
                title: "Couldn’t save offline",
                message: app.library.errorMessage ?? "The offline copy could not be created."
            )
        }
    }

    private func renew(retention: RetentionPeriod) async {
        isSaving = true
        defer { isSaving = false }

        let succeeded = await app.library.renew(id: postID, retention: retention)
        if succeeded {
            if let warning = app.library.saveWarning {
                detailAlert = DetailAlert(
                    title: "Kept for \(retention.days) days",
                    message: warning
                )
            }
        } else {
            detailAlert = DetailAlert(
                title: "Couldn’t keep the offline copy",
                message: app.library.errorMessage ?? "The timer could not be extended."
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
    let renew: (RetentionPeriod) -> Void

    var body: some View {
        Menu {
            if isSaved {
                Menu("Keep Longer") {
                    ForEach(RetentionPeriod.allCases) { period in
                        Button("\(period.days) Days") {
                            renew(period)
                        }
                    }
                }
            } else {
                ForEach(RetentionPeriod.allCases) { period in
                    Button("Save for \(period.days) Days") {
                        save(period)
                    }
                }
            }
        } label: {
            Image(systemName: isSaved ? "bookmark.fill" : "bookmark")
        }
        .disabled(isSaving)
        .accessibilityLabel(isSaved ? "Offline copy saved" : "Save for offline reading")
    }
}
