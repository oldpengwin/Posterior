import SwiftUI

struct DraftEditorView: View {
    @Environment(AppEnvironment.self) private var app
    @Environment(\.dismiss) private var dismiss

    let localID: UUID

    @State private var title = ""
    @State private var markdown = ""
    @State private var didLoad = false
    @State private var isSaving = false
    @State private var needsConversionWarning = false
    @State private var errorMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            TextField("Title", text: $title)
                .font(.lwDisplay(.title2, bold: true))
                .foregroundStyle(Color.lwTextPrimary)
                .textInputAutocapitalization(.sentences)
                .padding(.horizontal, 18)
                .padding(.top, 18)
                .padding(.bottom, 14)
                .onChange(of: title) { _, newValue in
                    guard didLoad else { return }
                    app.drafts.edit(localID: localID, title: newValue, markdown: markdown)
                }

            Divider().overlay(Color.lwHairline)

            ZStack(alignment: .topLeading) {
                if markdown.isEmpty {
                    Text("Write in Markdown…")
                        .font(.lwSerif(.body))
                        .foregroundStyle(Color.lwTextSecondary)
                        .padding(.horizontal, 22)
                        .padding(.top, 16)
                        .allowsHitTesting(false)
                }

                TextEditor(text: $markdown)
                    .font(.lwSerif(.body))
                    .foregroundStyle(Color.lwTextPrimary)
                    .scrollContentBackground(.hidden)
                    .background(Color.clear)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .onChange(of: markdown) { _, newValue in
                        guard didLoad else { return }
                        app.drafts.edit(localID: localID, title: title, markdown: newValue)
                    }
            }

            if needsConversionWarning {
                Text("This draft uses \(app.drafts.forum.accountName)’s rich-text editor. Saving here rewrites it as Markdown.")
                    .font(.caption)
                    .foregroundStyle(Color.lwTextSecondary)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .background(Color.lwPaper)
                    .overlay(alignment: .top) {
                        Rectangle().fill(Color.lwHairline).frame(height: 0.5)
                    }
            }
        }
        .background(Color.lwPage.ignoresSafeArea())
        .navigationTitle("Draft")
        .navigationBarTitleDisplayMode(.inline)
        .interactiveDismissDisabled(isSaving)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Close") {
                    Task {
                        await app.drafts.flushLocal()
                        dismiss()
                    }
                }
                .disabled(isSaving)
            }
            ToolbarItem(placement: .confirmationAction) {
                Button {
                    Task { await save() }
                } label: {
                    if isSaving {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Text("Save")
                    }
                }
                .disabled(isSaving)
            }
        }
        .task(id: localID) {
            guard let record = app.drafts.record(for: localID) else {
                didLoad = true
                errorMessage = "This draft is no longer on the device."
                return
            }
            title = record.title
            markdown = record.markdown
            needsConversionWarning = record.originalEditorType != nil
                && record.originalEditorType != "markdown"
            didLoad = true
        }
        .onDisappear {
            Task { await app.drafts.flushLocal() }
        }
        .alert(
            "Couldn’t save the draft",
            isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private func save() async {
        guard !isSaving else { return }
        isSaving = true
        defer { isSaving = false }
        await app.drafts.flushLocal()
        let saved = await app.drafts.save(localID: localID, authenticated: app.isSignedIn)
        if saved {
            dismiss()
        } else {
            errorMessage = app.drafts.errorMessage ?? "The draft could not be saved to \(app.drafts.forum.accountName)."
        }
    }
}
