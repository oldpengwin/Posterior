import SwiftUI

struct CommentsView: View {
    @Environment(AppEnvironment.self) private var app
    @Environment(\.openURL) private var openURL
    @Environment(\.dismiss) private var dismiss

    let postID: String
    let postTitle: String
    let sourceURL: String?
    let forum: Forum

    @State private var pageURL: URL?
    @State private var pageRequestID = UUID()
    @State private var pageIsReady = false
    @State private var isLoading = true
    @State private var isEmpty = false
    @State private var errorMessage: String?
    @State private var webViewFailed = false

    var body: some View {
        Group {
            if isLoading {
                ProgressView("Loading comments")
                    .font(.subheadline)
                    .foregroundStyle(Color.lwTextSecondary)
            } else if let errorMessage {
                ContentUnavailableView {
                    Label("Couldn’t load comments", systemImage: "bubble.right")
                } description: {
                    Text(errorMessage)
                } actions: {
                    Button("Try Again") {
                        Task { await load() }
                    }
                    .buttonStyle(.bordered)
                }
            } else if isEmpty {
                ContentUnavailableView(
                    "No comments yet",
                    systemImage: "bubble.right",
                    description: Text("This post has no comments on \(app.selectedForum.accountName).")
                )
            } else if webViewFailed {
                ContentUnavailableView {
                    Label("Couldn’t display the comments", systemImage: "bubble.right")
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
                        backgroundColor: forum.theme.page,
                        readerFontSize: app.settings.readerFontSize,
                        onOpenURL: { openURL($0) },
                        onLoadFinished: { pageIsReady = true },
                        onLoadFailed: { webViewFailed = true }
                    )
                    .background(forum.theme.page)

                    if !pageIsReady {
                        VStack(spacing: 10) {
                            ProgressView()
                            Text("Loading comments")
                                .font(.subheadline)
                                .foregroundStyle(Color.lwTextSecondary)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(forum.theme.page)
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("commentsLoading")
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(forum.theme.page.ignoresSafeArea())
        .navigationTitle("Comments")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Done") { dismiss() }
            }
        }
        .task(id: postID) {
            await load()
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
    }

    private func load() async {
        if let previousPage = pageURL {
            do {
                try await app.storage.removePage(at: previousPage)
            } catch {
                app.library.notePageCleanupFailure()
            }
        }
        isLoading = true
        errorMessage = nil
        isEmpty = false
        webViewFailed = false
        pageIsReady = false
        pageURL = nil

        do {
            let comments = try await app.api.comments(postID: postID, limit: 50)
            if comments.isEmpty {
                isEmpty = true
                isLoading = false
                return
            }

            let body = try HTMLProcessor.commentsBody(comments: comments, baseURL: forum.baseURL)
            if body.isEmpty {
                isEmpty = true
                isLoading = false
                return
            }

            let document = ReaderDocument(
                id: "comments-\(postID)",
                forum: forum,
                title: "Comments",
                context: "On \(postTitle)",
                author: "",
                authorURL: nil,
                postedAt: nil,
                readTimeMinutes: nil,
                scoreText: nil,
                sourceURL: sourceURL,
                bodyHTML: body,
                plainText: "",
                kind: .post,
                archiveID: nil
            )
            let page = try await app.storage.materializePage(
                for: document,
                readerFontSize: app.settings.readerFontSize
            )
            pageURL = page
            pageRequestID = UUID()
        } catch let error as APIError {
            errorMessage = error.userMessage
        } catch {
            errorMessage = "Comments could not be loaded. Try again."
        }
        isLoading = false
    }
}
