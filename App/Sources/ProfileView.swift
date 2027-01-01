import SwiftUI

struct ProfileView: View {
    @Environment(AppEnvironment.self) private var app

    let seed: LWUser

    @State private var user: LWUser
    @State private var posts: [LWPost] = []
    @State private var isLoading = true
    @State private var isLoadingMore = false
    @State private var hasMore = true
    @State private var errorMessage: String?

    init(seed: LWUser) {
        self.seed = seed
        _user = State(initialValue: seed)
    }

    var body: some View {
        List {
            Section {
                ProfileHeader(user: user)
                    .listRowInsets(EdgeInsets())
            }
            .listRowBackground(Color.lwPaper)

            if let errorMessage, !posts.isEmpty {
                Section {
                    Label(errorMessage, systemImage: "exclamationmark.triangle")
                        .font(.footnote)
                        .foregroundStyle(Color.lwTextSecondary)
                }
                .listRowBackground(Color.lwPaper)
            }

            if isLoading {
                Section {
                    ProgressView("Loading posts")
                        .frame(maxWidth: .infinity)
                        .foregroundStyle(Color.lwTextSecondary)
                }
                .listRowBackground(Color.lwPaper)
            } else if posts.isEmpty {
                Section {
                    Text(errorMessage ?? "No posts yet.")
                        .foregroundStyle(Color.lwTextSecondary)
                }
                .listRowBackground(Color.lwPaper)
            } else {
                Section {
                    ForEach(Array(posts.enumerated()), id: \.element.id) { index, post in
                        NavigationLink {
                            PostDetailView(postID: post.id, initialPost: post)
                        } label: {
                            PostRow(post: post, theme: app.selectedForum.theme)
                        }
                        .buttonStyle(.plain)
                        .listRowInsets(EdgeInsets())
                        if index < posts.count - 1 {
                            Divider().overlay(Color.lwHairline)
                        }
                    }

                    if hasMore {
                        Button {
                            Task { await loadMore() }
                        } label: {
                            HStack {
                                Spacer()
                                if isLoadingMore {
                                    ProgressView()
                                } else {
                                    Text("Load More")
                                        .fontWeight(.semibold)
                                }
                                Spacer()
                            }
                            .padding(.vertical, 4)
                        }
                        .disabled(isLoadingMore)
                    }
                } header: {
                    Text("Posts")
                }
                .listRowBackground(Color.lwPaper)
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Color.lwPage.ignoresSafeArea())
        .navigationTitle(user.name)
        .navigationBarTitleDisplayMode(.inline)
        .task(id: seed.id) {
            await loadInitial()
        }
        .refreshable {
            await loadInitial()
        }
    }

    private func loadInitial() async {
        isLoading = true
        errorMessage = nil
        posts = []
        hasMore = true
        defer { isLoading = false }

        if let slug = seed.profileSlug {
            do {
                user = try await app.api.userProfile(slug: slug)
            } catch APIError.notFound {
                user = seed
            } catch {
                user = seed
            }
        }

        do {
            let fetched = try await app.api.userPosts(userID: user.id, limit: 20, offset: 0)
                .filter { $0.draft != true }
            guard fetched.isEmpty == false else {
                posts = []
                hasMore = false
                return
            }
            posts = fetched
            hasMore = fetched.count == 20
        } catch let error as APIError {
            errorMessage = error.userMessage
        } catch {
            errorMessage = "Posts could not be loaded."
        }
    }

    private func loadMore() async {
        guard hasMore, !isLoadingMore else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        do {
            let fetched = try await app.api.userPosts(userID: user.id, limit: 20, offset: posts.count)
                .filter { $0.draft != true }
            posts.append(contentsOf: fetched)
            hasMore = fetched.count == 20
        } catch let error as APIError {
            errorMessage = error.userMessage
        } catch {
            errorMessage = "More posts could not be loaded."
        }
    }
}

private struct ProfileHeader: View {
    let user: LWUser

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 14) {
                LWMonogram(user: user, size: 64)
                VStack(alignment: .leading, spacing: 3) {
                    Text(user.name)
                        .font(.lwDisplay(.title2, bold: true))
                        .foregroundStyle(Color.lwTextPrimary)
                    if !user.handle.isEmpty {
                        Text(user.handle)
                            .font(.subheadline)
                            .foregroundStyle(Color.lwTextSecondary)
                    }
                    HStack(spacing: 14) {
                        if let karma = user.karma {
                            Text("\(String(format: "%.0f", karma)) karma")
                        }
                        if let count = user.postCount {
                            Text("\(count) posts")
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(Color.lwTextSecondary)
                }
            }

            if let bio = user.bio, !bio.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text(bio)
                    .font(.subheadline)
                    .foregroundStyle(Color.lwTextPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16)
    }
}
