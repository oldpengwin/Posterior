import SwiftUI

struct SearchView: View {
    @Environment(AppEnvironment.self) private var app

    @State private var query = ""
    @State private var results: [LWUser] = []
    @State private var isSearching = false
    @State private var hasSearched = false
    @State private var errorMessage: String?

    var body: some View {
        Group {
            if isSearching, results.isEmpty {
                ProgressView("Searching \(app.selectedForum.accountName)")
                    .font(.subheadline)
                    .foregroundStyle(Color.lwTextSecondary)
            } else if let errorMessage {
                ContentUnavailableView {
                    Label("Couldn’t search", systemImage: "magnifyingglass")
                } description: {
                    Text(errorMessage)
                }
            } else if results.isEmpty {
                emptyState
            } else {
                List(results) { user in
                    NavigationLink {
                        ProfileView(seed: user)
                    } label: {
                        SearchUserRow(user: user)
                    }
                    .listRowBackground(Color.lwPaper)
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .background(Color.lwPage)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.lwPage.ignoresSafeArea())
        .navigationTitle("Search")
        .searchable(
            text: $query,
            placement: .navigationBarDrawer(displayMode: .always),
            prompt: "Search profiles"
        )
        .task(id: "\(app.selectedForum.rawValue):\(query)") {
            await search()
        }
    }

    @ViewBuilder
    private var emptyState: some View {
        if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            ContentUnavailableView(
                "Find readers",
                systemImage: "magnifyingglass",
                description: Text("Search \(app.selectedForum.accountName) profiles by display name or username.")
            )
        } else if query.trimmingCharacters(in: .whitespacesAndNewlines).count < 2 {
            ContentUnavailableView(
                "Keep typing",
                systemImage: "magnifyingglass",
                description: Text("Search needs at least two characters.")
            )
        } else if hasSearched {
            ContentUnavailableView.search(text: query)
        } else {
            ContentUnavailableView(
                "Find readers",
                systemImage: "magnifyingglass",
                description: Text("Search \(app.selectedForum.accountName) profiles by display name or username.")
            )
        }
    }

    private func search() async {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else {
            results = []
            hasSearched = false
            errorMessage = nil
            isSearching = false
            return
        }

        do {
            try await Task.sleep(for: .milliseconds(300))
        } catch {
            return
        }
        guard !Task.isCancelled else { return }

        isSearching = true
        errorMessage = nil
        do {
            let found = try await app.api.searchUsers(query: trimmed)
            guard !Task.isCancelled, trimmed == query.trimmingCharacters(in: .whitespacesAndNewlines) else { return }
            results = found
            hasSearched = true
        } catch APIError.cancelled {
            return
        } catch let error as APIError {
            guard trimmed == query.trimmingCharacters(in: .whitespacesAndNewlines) else { return }
            errorMessage = error.userMessage
        } catch {
            guard trimmed == query.trimmingCharacters(in: .whitespacesAndNewlines) else { return }
            errorMessage = "Search needs a connection to \(app.selectedForum.accountName)."
        }
        if trimmed == query.trimmingCharacters(in: .whitespacesAndNewlines) {
            isSearching = false
        }
    }
}

private struct SearchUserRow: View {
    let user: LWUser

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            LWMonogram(user: user, size: 42)
            VStack(alignment: .leading, spacing: 3) {
                Text(user.name)
                    .font(.headline)
                    .foregroundStyle(Color.lwTextPrimary)
                    .lineLimit(1)
                if !user.handle.isEmpty {
                    Text(user.handle)
                        .font(.subheadline)
                        .foregroundStyle(Color.lwTextSecondary)
                        .lineLimit(1)
                }
                if let bio = user.bio, !bio.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text(bio)
                        .font(.footnote)
                        .foregroundStyle(Color.lwTextSecondary)
                        .lineLimit(2)
                }
                if let karma = user.karma {
                    Text("\(String(format: "%.0f", karma)) karma")
                        .font(.caption)
                        .foregroundStyle(Color.lwTextSecondary)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
    }
}
