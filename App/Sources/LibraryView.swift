import PosteriorCore
import SwiftUI

private enum LibrarySection: String, CaseIterable, Identifiable {
    case offline
    case drafts

    var id: String { rawValue }

    var title: String {
        switch self {
        case .offline: return "Offline"
        case .drafts: return "Drafts"
        }
    }
}

struct LibraryView: View {
    @Environment(AppEnvironment.self) private var app
    @State private var section: LibrarySection = .offline
    @State private var renewTarget: OfflineArticle?

    var body: some View {
        VStack(spacing: 0) {
            Picker("Library", selection: $section) {
                ForEach(LibrarySection.allCases) { section in
                    Text(section.title).tag(section)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 12)

            switch section {
            case .offline:
                offlineContent
            case .drafts:
                DraftsView()
            }
        }
        .background(Color.lwPage.ignoresSafeArea())
        .navigationTitle("Library")
        .task {
            if !app.library.isLoaded {
                await app.library.load()
            }
        }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                if Task.isCancelled { break }
                await app.library.pruneExpired()
            }
        }
        .confirmationDialog(
            "Keep offline for…",
            isPresented: Binding(
                get: { renewTarget != nil },
                set: { if !$0 { renewTarget = nil } }
            ),
            titleVisibility: .visible,
            presenting: renewTarget
        ) { article in
            ForEach(RetentionPeriod.allCases) { period in
                Button("\(period.days) Days") {
                    Task { _ = await app.library.renew(id: article.id, retention: period) }
                }
            }
            Button("Cancel", role: .cancel) { renewTarget = nil }
        } message: { _ in
            Text("Choose how long to keep this offline copy. The countdown starts again now.")
        }
    }

    @ViewBuilder
    private var offlineContent: some View {
        if let readerError = app.readerError {
            ContentUnavailableView(
                "Offline library unavailable",
                systemImage: "externaldrive.badge.exclamationmark",
                description: Text(readerError)
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if app.library.isLoading, app.library.articles.isEmpty {
            ProgressView("Opening your library")
                .font(.subheadline)
                .foregroundStyle(Color.lwTextSecondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if app.library.articles.isEmpty {
            ContentUnavailableView {
                Label("No saved posts", systemImage: "bookmark")
            } description: {
                Text(
                    app.library.errorMessage
                        ?? "Tap the bookmark on a post to save it for 3, 7, or 30 days. Expired copies leave this device."
                )
            } actions: {
                if app.library.errorMessage != nil {
                    Button("Try Again") {
                        Task { await app.library.load() }
                    }
                    .buttonStyle(.bordered)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            List {
                if let error = app.library.errorMessage {
                    Section {
                        Label(error, systemImage: "exclamationmark.triangle")
                            .font(.footnote)
                            .foregroundStyle(Color.lwTextSecondary)
                    }
                    .listRowBackground(Color.lwPaper)
                }

                if app.library.notificationsDenied {
                    Section {
                        Label(
                            "Countdown notifications are off. The expiry timer still applies.",
                            systemImage: "bell.slash"
                        )
                        .font(.footnote)
                        .foregroundStyle(Color.lwTextSecondary)
                    }
                    .listRowBackground(Color.lwPaper)
                }

                Section {
                    ForEach(app.library.articles) { article in
                        NavigationLink {
                            PostDetailView(postID: article.id, initialPost: nil)
                        } label: {
                            OfflineArticleRow(article: article)
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button(role: .destructive) {
                                Task { _ = await app.library.remove(id: article.id) }
                            } label: {
                                Label("Remove", systemImage: "trash")
                            }

                            if !article.isPermanent {
                                Button {
                                    renewTarget = article
                                } label: {
                                    Label("Keep Longer", systemImage: "calendar.badge.plus")
                                }
                                .tint(.lwMoss)
                            }
                        }
                    }
                } header: {
                    Text("Saved offline")
                } footer: {
                    Text("Offline copies leave this device when the period you chose ends.")
                }
                .listRowBackground(Color.lwPaper)
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(Color.lwPage)
            .refreshable {
                await app.library.load()
                await app.library.pruneExpired()
            }
        }
    }
}

private struct OfflineArticleRow: View {
    let article: OfflineArticle

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            content(now: context.date)
        }
    }

    private func content(now: Date) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(article.title)
                .font(.lwSerif(.headline, weight: .semibold))
                .foregroundStyle(Color.lwTextPrimary)
                .lineLimit(2)

            Text("\(article.sourceForum.title)  ·  \(article.author)  ·  \(article.sizeText)")
                .font(.footnote)
                .foregroundStyle(Color.lwTextSecondary)
                .lineLimit(1)

            if article.isPermanent {
                Text("Available until you remove it")
                    .font(.caption)
                    .foregroundStyle(Color.lwTextSecondary)
            } else {
                HStack(spacing: 5) {
                    Image(systemName: "clock")
                        .imageScale(.small)
                    Text(countdown(now: now))
                }
                .font(.caption)
                .foregroundStyle(Color.lwTextSecondary)

                ProgressView(
                    value: article.remaining(now: now),
                    total: article.retention?.seconds ?? OfflineWindow.duration
                )
                .progressViewStyle(.linear)
                .tint(.lwMoss)
                .accessibilityLabel("Time left to read")
            }
        }
        .padding(.vertical, 2)
    }

    private func countdown(now: Date) -> String {
        guard let days = article.daysLeft(now: now) else { return "" }
        switch days {
        case 0: return "Expires today"
        case 1: return "1 day left"
        default: return "\(days) days left"
        }
    }
}
