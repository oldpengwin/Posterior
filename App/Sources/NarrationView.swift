import PosteriorCore
import SwiftUI

struct NarrationView: View {
    @Environment(AppEnvironment.self) private var app
    @Environment(\.dismiss) private var dismiss

    private let speeds: [Double] = [0.75, 1.0, 1.25, 1.5, 1.75, 2.0]

    var body: some View {
        @Bindable var narration = app.narration
        let theme = narration.forum.theme

        VStack(spacing: 0) {
            if !narration.title.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text(narration.title)
                        .font(theme.serifHeadings ? .lwDisplay(.headline, bold: true) : .system(.headline, weight: .bold))
                        .foregroundStyle(theme.textPrimary)
                        .lineLimit(2)
                    if !narration.author.isEmpty {
                        Text(narration.author)
                            .font(.footnote)
                            .foregroundStyle(theme.textSecondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20)
                .padding(.top, 8)
            }

            Picker("Listening mode", selection: $narration.mode) {
                ForEach(ListeningMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .tint(theme.primary)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            content(narration)
        }
        .background(theme.page.ignoresSafeArea())
        .navigationTitle("Now Playing")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Done") { dismiss() }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            transport(narration)
        }
        .alert(
            "Narration",
            isPresented: Binding(
                get: { app.narration.errorMessage != nil },
                set: { if !$0 { app.narration.clearError() } }
            )
        ) {
            Button("OK", role: .cancel) { app.narration.clearError() }
        } message: {
            Text(app.narration.errorMessage ?? "")
        }
    }

    @ViewBuilder
    private func content(_ narration: NarrationController) -> some View {
        if narration.script == nil {
            ContentUnavailableView(
                "Nothing to read",
                systemImage: "text.alignleft",
                description: Text("Open a post and choose Listen to start narration.")
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            switch narration.mode {
            case .follow:
                NarrationFollowView(
                    script: narration.script,
                    currentParagraphID: narration.currentParagraphID,
                    currentSentenceID: narration.currentSentenceID,
                    currentWordRange: narration.currentWordRange,
                    theme: narration.forum.theme
                )
            case .focus:
                NarrationFocusView(word: narration.currentWordText, theme: narration.forum.theme)
            case .captions:
                NarrationCaptionsView(
                    current: narration.currentSentenceText,
                    next: narration.nextSentenceText,
                    currentWordRange: narration.currentWordRange,
                    theme: narration.forum.theme
                )
            }
        }
    }

    private func transport(_ narration: NarrationController) -> some View {
        let theme = narration.forum.theme
        return VStack(spacing: 10) {
            ProgressView(value: max(0, min(1, narration.progress)), total: 1)
                .tint(theme.primary)
                .accessibilityLabel("Narration progress")

            HStack(spacing: 22) {
                Button {
                    narration.previousSentence()
                } label: {
                    Image(systemName: "backward.end.fill")
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("Previous sentence")
                .disabled(!narration.canPlay)

                Button {
                    narration.toggle()
                } label: {
                    Image(systemName: narration.isSpeaking ? "pause.fill" : "play.fill")
                        .font(.title2)
                        .frame(width: 64, height: 64)
                        .background(theme.primary)
                        .foregroundStyle(.white)
                        .clipShape(Circle())
                }
                .accessibilityLabel(narration.isSpeaking ? "Pause narration" : "Play narration")
                .disabled(!narration.canPlay)

                Button {
                    narration.nextSentence()
                } label: {
                    Image(systemName: "forward.end.fill")
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("Next sentence")
                .disabled(!narration.canPlay)

                Spacer(minLength: 0)

                Menu {
                    ForEach(speeds, id: \.self) { speed in
                        Button {
                            app.settings.speechSpeed = speed
                        } label: {
                            if abs(app.settings.speechSpeed - speed) < 0.01 {
                                Label(speedLabel(speed), systemImage: "checkmark")
                            } else {
                                Text(speedLabel(speed))
                            }
                        }
                    }
                } label: {
                    Text(speedLabel(app.settings.speechSpeed))
                        .font(.footnote.monospacedDigit())
                        .frame(minWidth: 44, minHeight: 44)
                }
                .accessibilityLabel("Narration speed")
            }
            .foregroundStyle(theme.textPrimary)
        }
        .padding(.horizontal, 24)
        .padding(.top, 8)
        .padding(.bottom, 8)
        .background(.bar)
        .overlay(alignment: .top) {
            Rectangle().fill(theme.hairline).frame(height: 0.5)
        }
    }

    private func speedLabel(_ speed: Double) -> String {
        String(format: "%.2g×", speed)
    }
}

private struct NarrationFollowView: View {
    let script: NarrationScript?
    let currentParagraphID: Int?
    let currentSentenceID: Int?
    let currentWordRange: NSRange?
    let theme: ForumTheme

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 18) {
                    if let script {
                        ForEach(script.paragraphs) { paragraph in
                            NarrationParagraphText(
                                paragraph: paragraph,
                                currentSentenceID: currentSentenceID,
                                currentWordRange: currentWordRange,
                                theme: theme
                            )
                            .id(paragraph.id)
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 4)
                .padding(.bottom, 28)
            }
            .onAppear {
                if let currentParagraphID {
                    proxy.scrollTo(currentParagraphID, anchor: .center)
                }
            }
            .onChange(of: currentParagraphID) { _, newValue in
                guard let newValue else { return }
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) {
                    proxy.scrollTo(newValue, anchor: .center)
                }
            }
        }
    }
}

private struct NarrationParagraphText: View {
    let paragraph: NarrationParagraph
    let currentSentenceID: Int?
    let currentWordRange: NSRange?
    let theme: ForumTheme

    var body: some View {
        Text(attributedText)
            .font(.lwSerif(.body))
            .foregroundStyle(theme.textPrimary)
            .lineSpacing(5)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var attributedText: AttributedString {
        guard let currentSentenceID,
              let currentWordRange,
              let sentence = paragraph.sentences.first(where: { $0.id == currentSentenceID }) else {
            return AttributedString(paragraph.text)
        }

        let full = paragraph.text as NSString
        let global = NSRange(
            location: sentence.rangeInParagraph.location + currentWordRange.location,
            length: currentWordRange.length
        )
        guard global.location >= 0, global.location + global.length <= full.length,
              let range = Range(global, in: paragraph.text) else {
            return AttributedString(paragraph.text)
        }

        var result = AttributedString(String(paragraph.text[..<range.lowerBound]))
        var word = AttributedString(String(paragraph.text[range]))
        word.backgroundColor = theme.highlight
        word.foregroundColor = theme.textPrimary
        result.append(word)
        result.append(AttributedString(String(paragraph.text[range.upperBound...])))
        return result
    }
}

private struct NarrationFocusView: View {
    let word: String?
    let theme: ForumTheme

    var body: some View {
        VStack {
            Spacer()
            Text(attributedWord)
                .font(theme.serifHeadings ? .lwDisplay(size: 64) : .system(size: 64, weight: .bold))
                .foregroundStyle(theme.textPrimary)
                .minimumScaleFactor(0.32)
                .lineLimit(1)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
                .accessibilityLabel(word ?? "Waiting for narration")
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var attributedWord: AttributedString {
        guard let word, !word.isEmpty else { return AttributedString("…") }
        let characters = Array(word)
        let focus = min(RSVP.optimalRecognitionOffset(for: word), max(0, characters.count - 1))
        var result = AttributedString(String(characters[..<focus]))
        var focused = AttributedString(String(characters[focus]))
        focused.foregroundColor = theme.primary
        result.append(focused)
        if focus + 1 < characters.count {
            result.append(AttributedString(String(characters[(focus + 1)...])))
        }
        return result
    }
}

private struct NarrationCaptionsView: View {
    let current: String?
    let next: String?
    let currentWordRange: NSRange?
    let theme: ForumTheme

    var body: some View {
        VStack(alignment: .center, spacing: 18) {
            Spacer()
            if let current {
                Text(attributedCurrent(current))
                    .font(theme.serifHeadings ? .lwSerif(.title2, weight: .semibold) : .system(.title2, weight: .bold))
                    .foregroundStyle(theme.textPrimary)
                    .multilineTextAlignment(.center)
                    .lineLimit(4)
                    .minimumScaleFactor(0.75)
                    .padding(.horizontal, 24)
            } else {
                Text("Waiting for narration…")
                    .font(.lwSerif(.title3))
                    .foregroundStyle(theme.textSecondary)
            }
            if let next, !next.isEmpty {
                Text(next)
                    .font(.lwSerif(.title3))
                    .foregroundStyle(theme.textSecondary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                    .padding(.horizontal, 28)
            }
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func attributedCurrent(_ text: String) -> AttributedString {
        guard let currentWordRange else { return AttributedString(text) }
        let full = text as NSString
        guard currentWordRange.location >= 0,
              currentWordRange.location + currentWordRange.length <= full.length,
              let range = Range(currentWordRange, in: text) else {
            return AttributedString(text)
        }
        var result = AttributedString(String(text[..<range.lowerBound]))
        var word = AttributedString(String(text[range]))
        word.backgroundColor = theme.highlight
        word.foregroundColor = theme.textPrimary
        result.append(word)
        result.append(AttributedString(String(text[range.upperBound...])))
        return result
    }
}
