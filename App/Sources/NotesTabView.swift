import PosteriorCore
import SwiftUI
import UniformTypeIdentifiers

private enum NotesTabAlert: Identifiable {
    case deleteNote(PostNote)
    case message(title: String, message: String)

    var id: String {
        switch self {
        case .deleteNote(let note): return "delete-\(note.postID)"
        case .message(let title, let message): return "message-\(title)-\(message)"
        }
    }
}

struct NotesTabView: View {
    @Environment(AppEnvironment.self) private var app
    @Environment(\.scenePhase) private var scenePhase
    @State private var activeAlert: NotesTabAlert?
    @State private var showImporter = false
    @State private var importedPostID: String?
    @State private var isImporting = false

    private var theme: ForumTheme {
        app.selectedForum.theme
    }

    var body: some View {
        Group {
            if app.notes.isLoading, app.notes.notes.isEmpty {
                ProgressView("Opening your notes")
                    .font(.subheadline)
                    .foregroundStyle(theme.textSecondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if app.notes.notes.isEmpty {
                emptyState
            } else {
                notesList
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(theme.page.ignoresSafeArea())
        .navigationTitle("Notes")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if isImporting {
                    ProgressView()
                        .controlSize(.small)
                        .accessibilityLabel("Importing note")
                } else {
                    Button {
                        showImporter = true
                    } label: {
                        Label("Import note", systemImage: "square.and.arrow.down")
                    }
                    .accessibilityLabel("Import a note")
                    .disabled(app.notes.isLoading)
                }
            }
        }
        .task {
            await app.notes.loadIfNeeded()
            await app.notes.flush()
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .background else { return }
            Task { await app.notes.flush() }
        }
        .fileImporter(
            isPresented: $showImporter,
            allowedContentTypes: importContentTypes
        ) { result in
            handleImport(result)
        }
        .navigationDestination(item: $importedPostID) { postID in
            NoteDetailView(postID: postID)
        }
        .alert(item: $activeAlert) { alert in
            switch alert {
            case .deleteNote(let note):
                return Alert(
                    title: Text("Delete entire note?"),
                    message: Text("The Markdown file and all of its marks on the post will be removed. This can’t be undone."),
                    primaryButton: .destructive(Text("Delete")) {
                        Task { _ = await app.notes.deleteNote(postID: note.postID) }
                    },
                    secondaryButton: .cancel()
                )
            case .message(let title, let message):
                return Alert(
                    title: Text(title),
                    message: Text(message),
                    dismissButton: .default(Text("OK"))
                )
            }
        }
    }

    private var importContentTypes: [UTType] {
        // UTType has no built-in `.markdown` member on every iOS SDK; resolve
        // the Markdown UTIs from their extensions and keep plain text as the
        // universal fallback. The importer still rejects non-.md extensions.
        var types: [UTType] = [.plainText]
        for fileExtension in ["md", "markdown"] {
            if let type = UTType(filenameExtension: fileExtension), !types.contains(type) {
                types.append(type)
            }
        }
        return types
    }

    private func handleImport(_ result: Result<URL, Error>) {
        switch result {
        case .failure(let error):
            guard !isImportCancellation(error) else { return }
            activeAlert = .message(
                title: "Couldn’t import note",
                message: "The file picker couldn’t provide that note. Try choosing it again."
            )
        case .success(let url):
            guard !isImporting else { return }
            isImporting = true
            Task { @MainActor in
                defer { isImporting = false }
                switch await app.notes.importNote(from: url) {
                case .success(let note):
                    importedPostID = note.postID
                case .failure(let failure):
                    activeAlert = .message(
                        title: "Couldn’t import note",
                        message: failure.userMessage
                    )
                }
            }
        }
    }

    private func isImportCancellation(_ error: Error) -> Bool {
        if error is CancellationError { return true }
        let nsError = error as NSError
        return nsError.domain == NSCocoaErrorDomain && nsError.code == NSUserCancelledError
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
                            NoteRow(note: note, theme: theme)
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
                            activeAlert = .deleteNote(note)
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
            .listRowBackground(theme.paper)
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(theme.page)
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
                            .foregroundStyle(theme.textPrimary)
                    }
                    Text("Pull inwards from the right edge of a post to make a note at the line you are reading. Each note gathers its entries in reading order.")
                }
            }
        } actions: {
            if app.notes.loadErrorMessage != nil {
                Button("Try Again") {
                    Task { await app.notes.reload() }
                }
                .font(.body.weight(.semibold))
                .foregroundStyle(theme.primary)
                .buttonStyle(.plain)
            }

            Button("Import Note") {
                showImporter = true
            }
            .font(.body.weight(.semibold))
            .foregroundStyle(theme.primary)
            .buttonStyle(.plain)
            .disabled(isImporting || app.notes.loadErrorMessage != nil)
        }
    }
}

private struct NoteRow: View {
    let note: PostNote
    let theme: ForumTheme

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(note.displayTitle)
                .font(.lwSerif(.headline, weight: .semibold))
                .foregroundStyle(theme.textPrimary)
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
            .foregroundStyle(theme.textSecondary)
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
    @State private var showBrowser = false

    private var note: PostNote? {
        app.notes.note(for: postID)
    }

    private var noteForum: Forum? {
        guard let note, !note.forumName.isEmpty else { return nil }
        return Forum.allCases.first { $0.title == note.forumName }
    }

    /// PostDetailView loads through the selected forum's API client, so it can
    /// resolve the original post only when the note belongs to that forum.
    private var canOpenInReader: Bool {
        note != nil && noteForum == app.selectedForum
    }

    /// Imported notes from another forum (or with an unrecognised forum name)
    /// still have a source URL; the in-app browser resolves those instead of
    /// leaving the app for Safari. Only web links are handed to the browser.
    private var browserSourceURL: URL? {
        guard let note,
              let sourceURL = note.sourceURL,
              let url = URL(string: sourceURL),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else { return nil }
        return url
    }

    private var theme: ForumTheme {
        if let forum = noteForum {
            return forum.theme
        }
        return app.selectedForum.theme
    }

    @ViewBuilder
    private var openPostAction: some View {
        Group {
            if canOpenInReader {
                NavigationLink {
                    PostDetailView(postID: postID, initialPost: nil)
                } label: {
                    openPostLabel
                }
            } else if browserSourceURL != nil {
                Button {
                    showBrowser = true
                } label: {
                    openPostLabel
                }
            }
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 16)
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.paper)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(theme.hairline)
                .frame(height: 0.5)
        }
    }

    private var openPostLabel: some View {
        Label("Open original post", systemImage: "doc.text")
            .font(.subheadline.weight(.medium))
            .foregroundStyle(theme.primary)
            .frame(minHeight: 44, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
    }

    var body: some View {
        Group {
            if !app.notes.isLoaded {
                ProgressView("Opening note")
                    .font(.subheadline)
                    .foregroundStyle(theme.textSecondary)
            } else if note != nil {
                VStack(spacing: 0) {
                    if canOpenInReader || browserSourceURL != nil {
                        openPostAction
                    }

                    NoteComposerView(
                        postID: postID,
                        selectedEntryID: $selectedEntryID,
                        capturedAnchor: nil,
                        showsNewEntry: false,
                        theme: theme,
                        onClose: nil,
                        onNoteDeleted: { dismiss() }
                    )
                }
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
                    .accessibilityLabel("Delete entire note")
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
        .fullScreenCover(isPresented: $showBrowser) {
            if let url = browserSourceURL {
                InAppBrowserView(url: url)
            }
        }
        .alert("Delete entire note?", isPresented: $showDeleteConfirmation) {
            Button("Delete", role: .destructive) {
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
