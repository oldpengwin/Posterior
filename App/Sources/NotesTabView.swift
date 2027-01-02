import PosteriorCore
import SwiftUI

struct NotesTabView: View {
    @Environment(AppEnvironment.self) private var app
    @Environment(\.scenePhase) private var scenePhase
    @State private var pendingDelete: PostNote?

    var body: some View {
        Group {
            if app.notes.isLoading, app.notes.notes.isEmpty {
                ProgressView("Opening your notes")
                    .font(AppTypography.ui(.subheadline))
                    .foregroundStyle(Color.lwTextSecondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if app.notes.notes.isEmpty {
                emptyState
            } else {
                notesList
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.lwPage.ignoresSafeArea())
        .navigationTitle("Notes")
        .task {
            await app.notes.loadIfNeeded()
            await app.notes.flush()
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .background else { return }
            Task { await app.notes.flush() }
        }
        .alert(item: $pendingDelete) { note in
            Alert(
                title: Text("Delete this note?"),
                message: Text("The Markdown file and all of its marks on the post will be removed. This can’t be undone."),
                primaryButton: .destructive(Text("Delete")) {
                    Task { _ = await app.notes.deleteNote(postID: note.postID) }
                },
                secondaryButton: .cancel()
            )
        }
    }

    private var hasStatus: Bool {
        app.notes.recoveryMessage != nil || app.notes.errorMessage != nil
    }

    private var notesList: some View {
        List {
            if hasStatus {
                Section {
                    NotesStatusBanners()
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 4, trailing: 16))
            }

            Section {
                ForEach(app.notes.sortedNotes()) { note in
                    HStack(spacing: 10) {
                        NavigationLink {
                            NoteDetailView(postID: note.postID)
                        } label: {
                            NoteRow(note: note)
                        }

                        if let url = app.notes.fileURL(for: note.postID) {
                            ShareLink(item: url) {
                                Image(systemName: "square.and.arrow.up")
                                    .frame(width: 32, height: 44)
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Export \(note.displayTitle) as Markdown")
                        }
                    }
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button(role: .destructive) {
                            pendingDelete = note
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                    }
                }
            } header: {
                Text("Saved notes")
            } footer: {
                Text("Notes stay on this device. Each post keeps one Markdown file; the marks on a post reopen the matching entry.")
            }
            .listRowBackground(Color.lwPaper)
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Color.lwPage)
        .refreshable {
            await app.notes.flush()
            await app.notes.reload()
            await app.notes.flush()
        }
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label(
                app.notes.loadErrorMessage == nil ? "No notes yet" : "Couldn’t open your notes",
                systemImage: "note.text"
            )
        } description: {
            VStack(alignment: .leading, spacing: 8) {
                if let error = app.notes.loadErrorMessage {
                    Text(error)
                } else {
                    if let recovery = app.notes.recoveryMessage {
                        Text(recovery)
                            .foregroundStyle(Color.lwTextPrimary)
                    }
                    Text("Pull inwards from the right edge of a post to make a note at the line you are reading. Each note gathers its entries in reading order.")
                }
            }
        } actions: {
            if app.notes.loadErrorMessage != nil {
                Button("Try Again") {
                    Task { await app.notes.reload() }
                }
                .buttonStyle(.borderedProminent)
            }
        }
    }
}

private struct NoteRow: View {
    let note: PostNote

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(note.displayTitle)
                .font(.lwSerif(.headline, weight: .semibold))
                .foregroundStyle(Color.lwTextPrimary)
                .lineLimit(2)
                .multilineTextAlignment(.leading)

            HStack(spacing: 5) {
                Text(note.forumName.isEmpty ? "Notes" : note.forumName)
                Text("·")
                Text("\(note.entries.count) \(note.entries.count == 1 ? "entry" : "entries")")
                Text("·")
                Text("Updated")
                Text(note.updatedAt, style: .relative)
            }
            .font(.caption)
            .foregroundStyle(Color.lwTextSecondary)
            .lineLimit(1)
        }
        .padding(.vertical, 4)
    }
}

struct NoteDetailView: View {
    @Environment(AppEnvironment.self) private var app
    @Environment(\.dismiss) private var dismiss

    let postID: String
    @State private var selectedEntryID: UUID?
    @State private var showDeleteConfirmation = false

    private var note: PostNote? {
        app.notes.note(for: postID)
    }

    private var theme: ForumTheme {
        if let note, let forum = Forum.allCases.first(where: { $0.title == note.forumName }) {
            return forum.theme
        }
        return app.selectedForum.theme
    }

    var body: some View {
        Group {
            if !app.notes.isLoaded {
                ProgressView("Opening note")
                    .font(AppTypography.ui(.subheadline))
                    .foregroundStyle(theme.textSecondary)
            } else if note != nil {
                NoteComposerView(
                    postID: postID,
                    selectedEntryID: $selectedEntryID,
                    capturedAnchor: nil,
                    showsNewEntry: false,
                    theme: theme,
                    onClose: nil
                )
            } else {
                ContentUnavailableView(
                    "This note is no longer on this device",
                    systemImage: "note.text",
                    description: Text("It may have been deleted from another tab.")
                )
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(theme.page.ignoresSafeArea())
        .navigationTitle("Note")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if let url = app.notes.fileURL(for: postID) {
                    ShareLink(item: url) {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .accessibilityLabel("Export note as Markdown")
                }

                if note != nil {
                    Button(role: .destructive) {
                        showDeleteConfirmation = true
                    } label: {
                        Image(systemName: "trash")
                    }
                    .accessibilityLabel("Delete note")
                }
            }
        }
        .task {
            await app.notes.loadIfNeeded()
            await app.notes.flush()
        }
        .onChange(of: note?.updatedAt) { _, _ in
            // The share sheet reads the file, not memory. Keep the file current
            // while the editor is open so ShareLink always exports this version.
            Task { await app.notes.flush() }
        }
        .onDisappear {
            Task { await app.notes.flush() }
        }
        .confirmationDialog(
            "Delete this note?",
            isPresented: $showDeleteConfirmation,
            titleVisibility: .visible
        ) {
            Button("Delete Note", role: .destructive) {
                Task { await deleteNote() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The Markdown file and all of its marks on the post will be removed. This can’t be undone.")
        }
    }

    private func deleteNote() async {
        if await app.notes.deleteNote(postID: postID) {
            dismiss()
        }
    }
}
