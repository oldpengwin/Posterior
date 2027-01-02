import SwiftUI

struct HomeView: View {
    @Environment(AppEnvironment.self) private var app

    var body: some View {
        @Bindable var feed = app.feed
        let forum = app.selectedForum
        let theme = forum.theme

        ScrollView {
            VStack(spacing: 0) {
                if let error = feed.errorMessage, !feed.posts.isEmpty {
                    staleBanner(error, theme: theme)
                }

                if feed.isLoading, feed.posts.isEmpty {
                    ProgressView("Loading \(forum.title)")
                        .font(.subheadline)
                        .foregroundStyle(theme.textSecondary)
                        .padding(.vertical, 72)
                } else if feed.posts.isEmpty {
                    emptyState(forum: forum, theme: theme)
                } else if theme.usesCardGrid {
                    EAPostGrid(posts: feed.posts, theme: theme)
                } else {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(feed.posts.enumerated()), id: \.element.id) { index, post in
                            NavigationLink(value: post) {
                                PostRow(post: post, theme: theme)
                            }
                            .buttonStyle(.plain)
                            if index < feed.posts.count - 1 {
                                Divider()
                                    .overlay(theme.hairline)
                                    .padding(.leading, 70)
                            }
                        }
                    }
                    .background(theme.paper)
                    .overlay(alignment: .top) {
                        Rectangle().fill(theme.hairline).frame(height: 0.5)
                    }
                    .overlay(alignment: .bottom) {
                        Rectangle().fill(theme.hairline).frame(height: 0.5)
                    }
                }
            }
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
            .padding(.bottom, 24)
        }
        .background(theme.page.ignoresSafeArea())
        .safeAreaInset(edge: .top, spacing: 0) {
            VStack(spacing: 0) {
                SourceSwitcherBar()
                Picker("Feed order", selection: $feed.mode) {
                    ForEach(FeedMode.allCases) { mode in
                        Text(mode.title(for: forum)).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .tint(theme.primary)
                .background(theme.page)
                .overlay(alignment: .bottom) {
                    Rectangle()
                        .fill(theme.hairline)
                        .frame(height: 0.5)
                }
            }
        }
        .toolbar(.hidden, for: .navigationBar)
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

    private func emptyState(forum: Forum, theme: ForumTheme) -> some View {
        ContentUnavailableView {
            Label(
                app.feed.errorMessage == nil ? "Nothing to read yet" : "Couldn’t load the feed",
                systemImage: app.feed.errorMessage == nil ? "book" : "wifi.exclamationmark"
            )
        } description: {
            Text(app.feed.errorMessage ?? "\(forum.title) posts will appear here.")
        } actions: {
            Button("Try Again") {
                Task { await app.feed.refresh() }
            }
            .buttonStyle(.bordered)
        }
        .padding(.vertical, 48)
        .foregroundStyle(theme.textPrimary)
    }

    private func staleBanner(_ message: String, theme: ForumTheme) -> some View {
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
        .foregroundStyle(theme.textSecondary)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(theme.paper)
        .overlay(alignment: .bottom) {
            Rectangle().fill(theme.hairline).frame(height: 0.5)
        }
    }
}

private struct EAPostGrid: View {
    let posts: [LWPost]
    let theme: ForumTheme

    var body: some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 156), spacing: 12)],
            alignment: .leading,
            spacing: 12
        ) {
            ForEach(posts) { post in
                NavigationLink(value: post) {
                    EAPostCard(post: post, theme: theme)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
    }
}

private struct EAPostCard: View {
    let post: LWPost
    let theme: ForumTheme

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            image

            VStack(alignment: .leading, spacing: 6) {
                Text(post.title)
                    .font(.system(.headline, weight: .bold))
                    .foregroundStyle(theme.textPrimary)
                    .lineLimit(3)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)

                Text("\(post.authorLine) · \(post.ageText()) · \(post.readTimeText)")
                    .font(.caption)
                    .foregroundStyle(theme.textSecondary)
                    .lineLimit(2)

                HStack(spacing: 8) {
                    Text("\(post.scoreText) pts")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(theme.primary)
                    Spacer(minLength: 4)
                    Image(systemName: "bubble.right")
                        .imageScale(.small)
                    Text(commentText)
                }
                .font(.caption)
                .foregroundStyle(theme.textSecondary)
            }
            .padding(10)
        }
        .background(theme.paper)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(theme.hairline, lineWidth: 0.6)
        }
        .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(post.title). \(post.authorLine). \(post.ageText()). \(post.readTimeText). \(post.scoreText) points. \(commentText).")
    }

    @ViewBuilder
    private var image: some View {
        if let url = post.imageURL {
            AsyncImage(url: url) { phase in
                switch phase {
                case .success(let loaded):
                    loaded.resizable().scaledToFill()
                case .failure:
                    imagePlaceholder
                default:
                    imagePlaceholder
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 112)
            .clipped()
        } else {
            imagePlaceholder
        }
    }

    private var imagePlaceholder: some View {
        ZStack {
            theme.primary.opacity(0.12)
            Image(systemName: "lightbulb")
                .font(.title2)
                .foregroundStyle(theme.primary.opacity(0.65))
        }
        .frame(maxWidth: .infinity)
        .frame(height: 112)
    }

    private var commentText: String {
        guard let count = post.commentCount else { return "Comments" }
        if count == 0 { return "No comments" }
        if count == 1 { return "1 comment" }
        return "\(count) comments"
    }
}
