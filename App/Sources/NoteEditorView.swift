import PosteriorCore
import SwiftUI

struct NotesDrawerContext: Identifiable {
    let id = UUID()
    let postID: String
    let capturedAnchor: PostNoteAnchor
}

private enum NoteDeletionAlert: Identifiable {
    case entry(PostNoteEntry)
    case entireNote

    var id: String {
        switch self {
        case .entry(let entry): return "entry-\(entry.id.uuidString)"
        case .entireNote: return "entire-note"
        }
    }
}

struct NotesDrawerOverlay: View {
    let context: NotesDrawerContext
    @Binding var selectedEntryID: UUID?
    let theme: ForumTheme
    let onClose: () -> Void

    @State private var closeRequest = 0

    var body: some View {
        GeometryReader { proxy in
            let panelWidth = min(430, max(300, proxy.size.width * 0.90))

            ZStack(alignment: .trailing) {
                Color.black.opacity(0.36)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        closeRequest += 1
                    }
                    .accessibilityHidden(true)

                NoteComposerView(
                    postID: context.postID,
                    selectedEntryID: $selectedEntryID,
                    capturedAnchor: context.capturedAnchor,
                    showsNewEntry: true,
                    closeRequest: closeRequest,
                    theme: theme,
                    onClose: onClose,
                    onNoteDeleted: onClose
                )
                .frame(width: panelWidth)
                .frame(maxHeight: .infinity)
                .background(theme.paper)
                .overlay(alignment: .leading) {
                    Rectangle()
                        .fill(theme.hairline)
                        .frame(width: 0.5)
                }
                .shadow(color: .black.opacity(0.24), radius: 18, x: -6, y: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
        }
    }
}

@MainActor
struct NoteComposerView: View {
    @Environment(AppEnvironment.self) private var app
    @Environment(\.scenePhase) private var scenePhase

    let postID: String
    @Binding var selectedEntryID: UUID?
    let capturedAnchor: PostNoteAnchor?
    let showsNewEntry: Bool
    var closeRequest: Int = 0
    let theme: ForumTheme
    var onClose: (() -> Void)? = nil
    var onNoteDeleted: (() -> Void)? = nil

    @State private var transcriber = SpeechTranscriber()
    @State private var transcriptionStartTask: Task<Void, Never>?
    @State private var isRequestingTranscription = false
    @State private var localError: String?
    @State private var activeDeletionAlert: NoteDeletionAlert?
    @FocusState private var editorFocused: Bool

    private var note: PostNote? {
        app.notes.note(for: postID)
    }

    private var entries: [PostNoteEntry] {
        note?.orderedEntries ?? []
    }

    private var selectedEntry: PostNoteEntry? {
        guard let selectedEntryID else { return nil }
        return note?.entry(withID: selectedEntryID)
    }

    private var canTranscribe: Bool {
        selectedEntry != nil && !transcriber.isActive && !isRequestingTranscription
    }

    var body: some View {
        VStack(spacing: 0) {
            topBar

            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        titleBlock
                        NotesStatusBanners()
                        if let localError {
                            NoteBanner(
                                message: localError,
                                systemImage: "exclamationmark.triangle",
                                tint: .lwError
                            )
                        }
                        if let speechError = transcriber.errorMessage {
                            NoteBanner(
                                message: speechError,
                                systemImage: "mic.slash",
                                tint: .lwError
                            )
                        }
                        if let notice = transcriber.noticeMessage {
                            NoteBanner(
                                message: notice,
                                systemImage: "waveform",
                                tint: theme.textSecondary
                            )
                        }
                        if showsNewEntry, capturedAnchor != nil {
                            newEntryButton
                        }
                        recordingPanel
                        entryStrip
                        if let entry = selectedEntry {
                            editor(entry)
                                .id("note-editor")
                        } else {
                            Text("No note entry is selected.")
                                .font(.footnote)
                                .foregroundStyle(theme.textSecondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 14)
                    .padding(.bottom, 28)
                }
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: editorFocused) { _, focused in
                    guard focused else { return }
                    withAnimation(.easeOut(duration: 0.2)) {
                        proxy.scrollTo("note-editor", anchor: .bottom)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(theme.paper)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                transcriptToolbarControls
            }
        }
        .onAppear {
            ensureSelection()
            if onClose != nil {
                // The drawing opens ready to type, so the Transcribe control is
                // immediately available in the keyboard toolbar.
                Task { @MainActor in
                    await Task.yield()
                    editorFocused = true
                }
            }
        }
        .onChange(of: entries.map(\.id)) { _, _ in
            ensureSelection()
        }
        .onChange(of: closeRequest) { _, _ in
            close()
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase != .active else { return }
            // A permission sheet can make the app inactive while the start is
            // waiting; only leaving the foreground should abandon that start.
            if phase == .background,
               (transcriber.phase == .starting || isRequestingTranscription) {
                transcriptionStartTask?.cancel()
                transcriptionStartTask = nil
                isRequestingTranscription = false
                transcriber.discard()
            } else if transcriber.phase == .recording {
                transcriber.pause()
            }
            Task { await app.notes.flush() }
        }
        .onDisappear {
            finishBeforeLeaving()
        }
        .alert(item: $activeDeletionAlert) { alert in
            switch alert {
            case .entry(let entry):
                let isOnlyEntry = entries.count == 1
                return Alert(
                    title: Text("Delete this entry?"),
                    message: Text(
                        isOnlyEntry
                            ? "This is the only entry, so the whole note and its marks will be removed. This can’t be undone."
                            : "Only this entry will be removed. The other entries stay."
                    ),
                    primaryButton: .destructive(Text("Delete")) {
                        Task { await deleteEntry(entry) }
                    },
                    secondaryButton: .cancel()
                )
            case .entireNote:
                return Alert(
                    title: Text("Delete entire note?"),
                    message: Text("The Markdown file and all of its marks on the post will be removed. This can’t be undone."),
                    primaryButton: .destructive(Text("Delete")) {
                        Task { await deleteEntireNote() }
                    },
                    secondaryButton: .cancel()
                )
            }
        }
    }

    private var topBar: some View {
        HStack(spacing: 8) {
            Text("Notes")
                .font(.lwSerif(.headline, weight: .semibold))
                .foregroundStyle(theme.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)

            Spacer(minLength: 4)

            HStack(spacing: 0) {
                if transcriber.phase == .idle, !isRequestingTranscription {
                    Button {
                        startTranscription()
                    } label: {
                        Image(systemName: "mic.fill")
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(theme.primary)
                    .disabled(!canTranscribe)
                    .opacity(canTranscribe ? 1 : 0.35)
                    .accessibilityLabel("Transcribe a note")
                }

                if showsNewEntry, capturedAnchor != nil {
                    Button {
                        addNewEntry()
                    } label: {
                        Image(systemName: "plus")
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(theme.primary)
                    .disabled(!noteActionsEnabled || note == nil)
                    .opacity(noteActionsEnabled && note != nil ? 1 : 0.35)
                    .accessibilityLabel("New note here")
                    .accessibilityHint("Adds a new timestamped entry at the place you pulled the notes drawer from.")
                }

                if onClose != nil {
                    Button(role: .destructive) {
                        activeDeletionAlert = .entireNote
                    } label: {
                        Image(systemName: "trash")
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Color.lwError)
                    .disabled(!noteActionsEnabled)
                    .opacity(noteActionsEnabled ? 1 : 0.35)
                    .accessibilityLabel("Delete entire note")

                    Button {
                        close()
                    } label: {
                        Text("Done")
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(theme.primary)
                    .accessibilityLabel("Save and close notes")
                }
            }
            .layoutPriority(1)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 2)
        .frame(minHeight: 48)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(theme.hairline)
                .frame(height: 0.5)
        }
    }

    private var noteActionsEnabled: Bool {
        !transcriber.isActive && !isRequestingTranscription
    }

    private var titleBlock: some View {
        VStack(alignment: .leading, spacing: 5) {
            if onClose != nil {
                Button {
                    close()
                } label: {
                    Label("Back to post", systemImage: "chevron.left")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(theme.primary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Back to the original post")
            }

            Text(note?.displayTitle ?? "Post note")
                .font(.lwSerif(.title3, weight: .semibold))
                .foregroundStyle(theme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)

            Text("\(note?.forumName ?? app.selectedForum.title) · \(entryCountText)")
                .font(.caption)
                .foregroundStyle(theme.textSecondary)
        }
    }

    private var entryCountText: String {
        let count = entries.count
        return "\(count) \(count == 1 ? "entry" : "entries")"
    }

    private var newEntryButton: some View {
        Button {
            addNewEntry()
        } label: {
            Label("New note here", systemImage: "plus.circle")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(theme.primary)
                .frame(minHeight: 36, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!noteActionsEnabled || note == nil)
        .opacity(noteActionsEnabled && note != nil ? 1 : 0.35)
        .accessibilityHint("Adds a new timestamped entry at the place you pulled the notes drawer from.")
    }

    @ViewBuilder
    private var recordingPanel: some View {
        if transcriber.phase != .idle || isRequestingTranscription {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    if isPreparingSpeech {
                        ProgressView()
                            .controlSize(.small)
                            .tint(theme.primary)
                    } else {
                        Circle()
                            .fill(transcriber.phase == .recording ? Color.red : Color.orange)
                            .frame(width: 8, height: 8)
                    }
                    Text(recordingStatusText)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(theme.textPrimary)
                    Spacer()
                    Text(clockText(transcriber.elapsed))
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(theme.textSecondary)
                        .accessibilityLabel("Transcription time \(clockText(transcriber.elapsed))")
                }

                if !transcriber.transcript.isEmpty {
                    Text(transcriber.transcript)
                        .font(.footnote)
                        .foregroundStyle(theme.textPrimary)
                        .lineLimit(5)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else if !isPreparingSpeech {
                    Text("Speak naturally. The raw words go into this note when you tap End.")
                        .font(.footnote)
                        .foregroundStyle(theme.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                if isPreparingSpeech {
                    Button {
                        cancelTranscriptionStart()
                    } label: {
                        Text("Cancel")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(theme.primary)
                            .frame(minHeight: 36, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                } else {
                    HStack(spacing: 18) {
                        if transcriber.phase == .recording {
                            Button {
                                transcriber.pause()
                            } label: {
                                Label("Pause", systemImage: "pause.fill")
                            }
                            .foregroundStyle(theme.primary)
                        } else {
                            Button {
                                transcriber.resume()
                            } label: {
                                Label("Resume", systemImage: "play.fill")
                            }
                            .foregroundStyle(theme.primary)
                        }
                        Button {
                            commitTranscript()
                        } label: {
                            Label("End", systemImage: "stop.fill")
                        }
                        .foregroundStyle(theme.primary)
                        Button(role: .destructive) {
                            discardTranscript()
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                        .foregroundStyle(Color.lwError)
                    }
                    .font(.subheadline.weight(.medium))
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .top) {
                Rectangle()
                    .fill(theme.hairline)
                    .frame(height: 0.5)
            }
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(theme.hairline)
                    .frame(height: 0.5)
            }
        }
    }

    private var isPreparingSpeech: Bool {
        transcriber.phase == .starting || isRequestingTranscription
    }

    private var recordingStatusText: String {
        if isPreparingSpeech { return "Preparing microphone" }
        if transcriber.phase == .paused { return "Paused" }
        return "Recording"
    }

    private var entryStrip: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("Entries, in post order")
                .font(.caption.weight(.semibold))
                .foregroundStyle(theme.textSecondary)
                .textCase(.uppercase)

            if entries.isEmpty {
                Text("No entries yet.")
                    .font(.footnote)
                    .foregroundStyle(theme.textSecondary)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                            entryChip(entry, index: index)
                        }
                    }
                    .padding(.vertical, 1)
                }
            }
        }
    }

    private func entryChip(_ entry: PostNoteEntry, index: Int) -> some View {
        let isSelected = entry.id == selectedEntryID
        let preview: String = {
            let snippet = entry.anchor.snippet.trimmingCharacters(in: .whitespacesAndNewlines)
            if !snippet.isEmpty { return snippet }
            let text = entry.text.trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? "Empty entry" : text
        }()

        return HStack(spacing: 0) {
            Button {
                select(entry)
            } label: {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Entry \(index + 1) · \(entry.createdAt.formatted(date: .omitted, time: .shortened))")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(isSelected ? theme.textPrimary : theme.textSecondary)
                    Text(preview)
                        .font(.caption)
                        .foregroundStyle(theme.textPrimary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .frame(width: 144, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!noteActionsEnabled)
            .accessibilityLabel("Entry \(index + 1), \(entry.createdAt.formatted(date: .abbreviated, time: .shortened))")
            .accessibilityAddTraits(isSelected ? .isSelected : AccessibilityTraits())

            Button(role: .destructive) {
                activeDeletionAlert = .entry(entry)
            } label: {
                Image(systemName: "trash")
                    .font(.caption)
                    .frame(width: 36, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(Color.lwError)
            .disabled(!noteActionsEnabled)
            .accessibilityLabel("Delete entry \(index + 1)")
            .accessibilityHint("Deletes only this entry.")
        }
        .frame(width: 180, alignment: .leading)
        .opacity(noteActionsEnabled ? 1 : 0.45)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(isSelected ? theme.primary : theme.hairline)
                .frame(height: isSelected ? 2 : 0.5)
        }
        .accessibilityElement(children: .contain)
    }

    private func editor(_ entry: PostNoteEntry) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("Main note")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(theme.textSecondary)
                    .textCase(.uppercase)
                Spacer()
                Text("Position \(entry.anchor.blockIndex + 1) · \(percentText(entry.anchor.scrollFraction)) through post")
                    .font(.caption2)
                    .foregroundStyle(theme.textSecondary)
            }

            HStack(spacing: 5) {
                Image(systemName: "clock")
                Text(entry.createdAt.formatted(date: .abbreviated, time: .shortened))
                if entry.updatedAt > entry.createdAt {
                    Text("·")
                    Text("edited \(entry.updatedAt.formatted(date: .omitted, time: .shortened))")
                }
            }
            .font(.caption2)
            .foregroundStyle(theme.textSecondary)

            TextEditor(text: textBinding)
                .font(noteBodyFont)
                .foregroundStyle(theme.textPrimary)
                .scrollContentBackground(.hidden)
                .background(Color.clear)
                .frame(minHeight: 170, idealHeight: 220)
                .focused($editorFocused)
                .accessibilityLabel("Main note text")
                .overlay(alignment: .topLeading) {
                    if textBinding.wrappedValue.isEmpty {
                        Text("Write your note here…")
                            .font(noteBodyFont)
                            .foregroundStyle(theme.textSecondary.opacity(0.72))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 8)
                            .allowsHitTesting(false)
                    }
                }

            if !entry.anchor.snippet.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text("“\(entry.anchor.snippet)”")
                    .font(.caption)
                    .foregroundStyle(theme.textSecondary)
                    .lineLimit(3)
            }

            Button(role: .destructive) {
                activeDeletionAlert = .entry(entry)
            } label: {
                Label("Delete this note", systemImage: "trash")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Color.lwError)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!noteActionsEnabled)
            .opacity(noteActionsEnabled ? 1 : 0.35)
            .accessibilityHint("Deletes only this entry. Other entries in the note are kept.")
        }
    }

    /// Notes are writing surfaces, so they use the same reading face as the
    /// article and narration: New York, or OpenDyslexic through AppTypography.
    private var noteBodyFont: Font {
        AppTypography.reading(size: AppTypography.size(for: .body))
    }

    private var textBinding: Binding<String> {
        Binding(
            get: { selectedEntry?.text ?? "" },
            set: { newValue in
                guard let entryID = selectedEntryID else { return }
                app.notes.updateEntryText(
                    postID: postID,
                    entryID: entryID,
                    text: newValue
                )
            }
        )
    }

    @ViewBuilder
    private var transcriptToolbarControls: some View {
        if isPreparingSpeech {
            ProgressView()
                .controlSize(.small)
                .tint(theme.primary)
                .accessibilityLabel("Preparing microphone")
            Button(role: .destructive) {
                cancelTranscriptionStart()
            } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.plain)
            .foregroundStyle(Color.lwError)
            .accessibilityLabel("Cancel transcription")
        } else if transcriber.phase == .idle {
            Button {
                startTranscription()
            } label: {
                Label("Transcribe", systemImage: "mic.fill")
            }
            .buttonStyle(.plain)
            .foregroundStyle(theme.primary)
            .disabled(!canTranscribe)
            .opacity(canTranscribe ? 1 : 0.35)
            .accessibilityLabel("Transcribe a note")
        } else {
            Text(clockText(transcriber.elapsed))
                .font(.footnote.monospacedDigit())
                .foregroundStyle(theme.textSecondary)
                .accessibilityLabel("Transcription time \(clockText(transcriber.elapsed))")

            if transcriber.phase == .recording {
                Button {
                    transcriber.pause()
                } label: {
                    Image(systemName: "pause.fill")
                }
                .buttonStyle(.plain)
                .foregroundStyle(theme.primary)
                .accessibilityLabel("Pause transcription")
            } else {
                Button {
                    transcriber.resume()
                } label: {
                    Image(systemName: "play.fill")
                }
                .buttonStyle(.plain)
                .foregroundStyle(theme.primary)
                .accessibilityLabel("Resume transcription")
            }

            Button {
                commitTranscript()
            } label: {
                Image(systemName: "stop.fill")
            }
            .buttonStyle(.plain)
            .foregroundStyle(theme.primary)
            .accessibilityLabel("End transcription and add it to this note")

            Button(role: .destructive) {
                discardTranscript()
            } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.plain)
            .foregroundStyle(Color.lwError)
            .accessibilityLabel("Delete this recording")
        }

        Spacer()
    }

    private func startTranscription() {
        guard canTranscribe else { return }
        localError = nil
        isRequestingTranscription = true
        // Pausing narration and stopping noise happen only when the microphone
        // actually opens. These states are not resumed automatically later.
        transcriber.onWillStartAudio = {
            app.narration.pause()
            app.noise.stop()
        }

        transcriptionStartTask?.cancel()
        transcriptionStartTask = Task { [transcriber] in
            await transcriber.start()
            isRequestingTranscription = false
            transcriptionStartTask = nil
        }
    }

    private func cancelTranscriptionStart() {
        transcriptionStartTask?.cancel()
        transcriptionStartTask = nil
        isRequestingTranscription = false
        if transcriber.phase == .starting {
            transcriber.discard()
        }
    }

    private func commitTranscript() {
        guard transcriber.phase == .recording || transcriber.phase == .paused else { return }
        let raw = transcriber.end()
        guard !raw.isEmpty else {
            localError = "No speech was transcribed. Check that your microphone is working, then try again."
            return
        }
        guard let entryID = selectedEntry?.id ?? entries.first?.id else {
            localError = "There isn’t an open entry to receive this transcript."
            return
        }
        if !app.notes.appendTranscript(
            postID: postID,
            entryID: entryID,
            transcript: raw
        ) {
            localError = "The transcript couldn’t be added because this note is no longer available."
        } else {
            localError = nil
            editorFocused = true
        }
    }

    private func discardTranscript() {
        transcriber.discard()
        transcriptionStartTask?.cancel()
        transcriptionStartTask = nil
        isRequestingTranscription = false
        localError = nil
    }

    private func deleteEntry(_ entry: PostNoteEntry) async {
        let wasSelected = entry.id == selectedEntryID
        let outcome = await app.notes.deleteEntry(postID: postID, entryID: entry.id)
        switch outcome {
        case .deletedEntry(let nextEntryID):
            if wasSelected, let nextEntryID {
                selectedEntryID = nextEntryID
            }
            localError = nil
        case .deletedNote:
            localError = nil
            notifyNoteDeleted()
        case .notFound:
            localError = "That entry is no longer in this note."
        case .failed:
            localError = app.notes.errorMessage ?? "That note couldn’t be deleted. Try again."
        }
    }

    private func deleteEntireNote() async {
        if await app.notes.deleteNote(postID: postID) {
            localError = nil
            notifyNoteDeleted()
        } else {
            localError = app.notes.errorMessage ?? "That note couldn’t be deleted. Try again."
        }
    }

    private func notifyNoteDeleted() {
        if let onNoteDeleted {
            onNoteDeleted()
        } else {
            onClose?()
        }
    }

    private func close() {
        transcriptionStartTask?.cancel()
        if transcriber.phase == .starting || isRequestingTranscription {
            cancelTranscriptionStart()
        } else if transcriber.phase == .recording || transcriber.phase == .paused {
            commitTranscript()
        }
        onClose?()
    }

    private func finishBeforeLeaving() {
        transcriptionStartTask?.cancel()
        if transcriber.phase == .starting || isRequestingTranscription {
            cancelTranscriptionStart()
        } else if transcriber.phase == .recording || transcriber.phase == .paused {
            commitTranscript()
        }
    }

    private func select(_ entry: PostNoteEntry) {
        selectedEntryID = entry.id
        app.notes.selectEntry(postID: postID, entryID: entry.id)
        localError = nil
    }

    private func addNewEntry() {
        guard let capturedAnchor,
              let entryID = app.notes.addEntry(
                postID: postID,
                anchor: capturedAnchor
              ) else { return }
        selectedEntryID = entryID
        localError = nil
        editorFocused = true
    }

    private func ensureSelection() {
        if let selectedEntryID, entries.contains(where: { $0.id == selectedEntryID }) {
            app.notes.selectEntry(postID: postID, entryID: selectedEntryID)
            return
        }
        let remembered = app.notes.selectedEntryID(for: postID)
        let fallback = entries.first?.id
        selectedEntryID = remembered ?? fallback
        if let selectedEntryID {
            app.notes.selectEntry(postID: postID, entryID: selectedEntryID)
        }
    }

    private func percentText(_ fraction: Double) -> String {
        "\(Int((fraction * 100).rounded()))%"
    }

    private func clockText(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded(.down)))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let remainder = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, remainder)
        }
        return String(format: "%02d:%02d", minutes, remainder)
    }
}

struct NoteBanner: View {
    let message: String
    let systemImage: String
    let tint: Color
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: systemImage)
                .imageScale(.small)
                .padding(.top, 2)
            Text(message)
                .font(.footnote)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(tint)
                    .buttonStyle(.plain)
            }
        }
        .foregroundStyle(tint)
        .padding(.vertical, 3)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct NotesStatusBanners: View {
    @Environment(AppEnvironment.self) private var app

    var body: some View {
        if let recoveryMessage = app.notes.recoveryMessage {
            NoteBanner(
                message: recoveryMessage,
                systemImage: "info.circle",
                tint: .lwTextSecondary
            )
        }
        if let errorMessage = app.notes.errorMessage {
            NoteBanner(
                message: errorMessage,
                systemImage: "exclamationmark.triangle",
                tint: .lwError,
                actionTitle: retryTitle,
                action: retryAction
            )
        }
    }

    private var retryTitle: String? {
        if app.notes.loadErrorMessage != nil || app.notes.saveErrorMessage != nil {
            return "Try Again"
        }
        return nil
    }

    private func retryAction() {
        if app.notes.saveErrorMessage != nil {
            app.notes.retryFailedSaves()
        }
        if app.notes.loadErrorMessage != nil {
            Task { await app.notes.reload() }
        }
        Task { await app.notes.flush() }
    }
}
