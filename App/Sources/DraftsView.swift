import SwiftUI

struct DraftsView: View {
    @Environment(AppEnvironment.self) private var app
    @State private var editingDraft: DraftRecord?
    @State private var showLogin = false

    var body: some View {
        Group {
            if !app.isSignedIn {
                signInState
            } else if app.drafts.isLoading, app.drafts.drafts.isEmpty {
                ProgressView("Loading drafts")
                    .font(.subheadline)
                    .foregroundStyle(Color.lwTextSecondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if app.drafts.drafts.isEmpty {
                emptyState
            } else {
                draftList
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.lwPage)
        .toolbar {
            if app.isSignedIn {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task {
                            guard let id = await app.drafts.createNew(authenticated: true),
                                  let record = app.drafts.record(for: id) else { return }
                            editingDraft = record
                        }
                    } label: {
                        Label("New Draft", systemImage: "square.and.pencil")
                    }
                    .accessibilityLabel("New Draft")
                }
            }
        }
        .sheet(isPresented: $showLogin) {
            NavigationStack {
                LoginView()
            }
        }
        .sheet(item: $editingDraft, onDismiss: {
            Task { await app.drafts.flushLocal() }
        }) { record in
            NavigationStack {
                DraftEditorView(localID: record.localID)
            }
        }
        .task(id: app.isSignedIn) {
            guard app.isSignedIn else { return }
            await app.drafts.load(authenticated: true)
            await app.drafts.syncPending(authenticated: true)
        }
    }

    private var signInState: some View {
        ContentUnavailableView {
            Label("Drafts", systemImage: "square.and.pencil")
        } description: {
            Text("Sign in to write drafts in your own \(app.selectedForum.accountName) account.")
        } actions: {
            Button("Sign In") {
                showLogin = true
            }
            .buttonStyle(.borderedProminent)
            .tint(app.selectedForum.theme.primary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label("No drafts", systemImage: "doc.text")
        } description: {
            Text("New drafts are written in Markdown and saved to \(app.selectedForum.accountName).")
        } actions: {
            Button("New Draft") {
                Task {
                    guard let id = await app.drafts.createNew(authenticated: true),
                          let record = app.drafts.record(for: id) else { return }
                    editingDraft = record
                }
            }
            .buttonStyle(.bordered)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var draftList: some View {
        List {
            if let warning = app.drafts.syncWarning {
                Section {
                    Label(warning, systemImage: "exclamationmark.triangle")
                        .font(.footnote)
                        .foregroundStyle(Color.lwTextSecondary)
                }
                .listRowBackground(Color.lwPaper)
            }

            if let error = app.drafts.errorMessage {
                Section {
                    Text(error)
                        .font(.footnote)
                        .foregroundStyle(Color.lwError)
                }
                .listRowBackground(Color.lwPaper)
            }

            Section {
                ForEach(app.drafts.drafts) { record in
                    Button {
                        editingDraft = record
                    } label: {
                        DraftRow(record: record)
                    }
                    .buttonStyle(.plain)
                }
            } header: {
                Text("Your drafts")
            } footer: {
                Text("Local recovery copies stay on this device. The source of truth is your \(app.selectedForum.accountName) account.")
            }
            .listRowBackground(Color.lwPaper)
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Color.lwPage)
        .refreshable {
            await app.drafts.load(authenticated: true)
            await app.drafts.syncPending(authenticated: true)
        }
    }
}

private struct DraftRow: View {
    let record: DraftRecord

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(record.displayTitle)
                .font(.lwSerif(.headline, weight: .semibold))
                .foregroundStyle(Color.lwTextPrimary)
                .lineLimit(2)
            HStack(spacing: 6) {
                Text(LWPost.ageText(for: record.updatedAt))
                Text("·")
                Text(statusText)
            }
            .font(.caption)
            .foregroundStyle(Color.lwTextSecondary)
        }
    }

    private var statusText: String {
        if record.isPending {
            return record.serverID == nil ? "On this device" : "Pending sync"
        }
        return "Synced"
    }
}
