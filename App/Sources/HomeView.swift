import SwiftUI

struct HomeView: View {
    @Environment(AppEnvironment.self) private var app

    var body: some View {
        @Bindable var feed = app.feed

        ScrollView {
            VStack(spacing: 0) {
                Picker("Feed order", selection: $feed.mode) {
                    ForEach(FeedMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 12)

                if let error = feed.errorMessage, !feed.posts.isEmpty {
                    staleBanner(error)
                }

                if feed.isLoading, feed.posts.isEmpty {
                    ProgressView("Loading LessWrong")
                        .font(.subheadline)
                        .foregroundStyle(Color.lwTextSecondary)
                        .padding(.vertical, 72)
                } else if feed.posts.isEmpty {
                    emptyState
                } else {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(feed.posts.enumerated()), id: \.element.id) { index, post in
                            NavigationLink(value: post) {
                                PostRow(post: post)
                            }
                            .buttonStyle(.plain)
                            if index < feed.posts.count - 1 {
                                Divider()
                                    .overlay(Color.lwHairline)
                                    .padding(.leading, 70)
                            }
                        }
                    }
                    .lwPaperPanel()
                }
            }
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
            .padding(.bottom, 24)
        }
        .background(Color.lwPage.ignoresSafeArea())
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                WordmarkView()
            }
        }
        .task(id: feed.mode) {
            await feed.loadIfNeeded()
        }
        .refreshable {
            await feed.refresh()
        }
        .navigationDestination(for: LWPost.self) { post in
            PostDetailView(postID: post.id, initialPost: post)
        }
        .accessibilityIdentifier("homeScreen")
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label(app.feed.errorMessage == nil ? "Nothing to read yet" : "Couldn’t load the feed",
                  systemImage: app.feed.errorMessage == nil ? "book" : "wifi.exclamationmark")
        } description: {
            Text(app.feed.errorMessage ?? "LessWrong’s newest posts will appear here.")
        } actions: {
            Button("Try Again") {
                Task { await app.feed.refresh() }
            }
            .buttonStyle(.bordered)
        }
        .padding(.vertical, 48)
    }

    private func staleBanner(_ message: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "exclamationmark.triangle")
                .imageScale(.small)
            Text(message)
                .font(.footnote)
                .lineLimit(2)
            Spacer(minLength: 8)
            Button("Retry") {
                Task { await app.feed.refresh() }
            }
            .font(.footnote.weight(.semibold))
        }
        .foregroundStyle(Color.lwTextSecondary)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Color.lwPaper)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color.lwHairline).frame(height: 0.5)
        }
    }
}

struct WordmarkView: View {
    var body: some View {
        Text("LESSWRONG")
            .font(.lwWordmark)
            .tracking(1.1)
            .foregroundStyle(Color.lwTextPrimary)
            .accessibilityLabel("LessWrong")
    }
}
