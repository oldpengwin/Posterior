import PosteriorCore
import SwiftUI

struct NarrationView: View {
    @Environment(AppEnvironment.self) private var app
    @Environment(\.dismiss) private var dismiss

    @State private var scrubTime: TimeInterval?
    @State private var wasPlayingBeforeScrub = false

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
        .onChange(of: app.settings.speechSpeed) { _, _ in
            app.narration.reconfigureIfNeeded()
        }
        .onChange(of: app.settings.speechPitch) { _, _ in
            app.narration.reconfigureIfNeeded()
        }
        .onChange(of: app.settings.speechVoiceIdentifier) { _, _ in
            app.narration.reconfigureIfNeeded()
        }
    }

    @ViewBuilder
    private func content(_ narration: NarrationController) -> some View {
        let fontSize = app.settings.readerFontSize
        if narration.isPreparing {
            VStack(spacing: 12) {
                ProgressView()
                Text("Preparing narration…")
                    .font(.subheadline)
                    .foregroundStyle(narration.forum.theme.textSecondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if narration.script == nil {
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
                    fontSize: fontSize,
                    theme: narration.forum.theme
                )
            case .focus:
                NarrationFocusView(
                    word: narration.currentWordText,
                    fontSize: fontSize,
                    theme: narration.forum.theme
                )
            case .captions:
                NarrationCaptionsView(
                    current: narration.currentSentenceText,
                    next: narration.nextSentenceText,
                    currentWordRange: narration.currentWordRange,
                    fontSize: fontSize,
                    theme: narration.forum.theme
                )
            }
        }
    }

    private func transport(_ narration: NarrationController) -> some View {
        let theme = narration.forum.theme
        let position = scrubTime ?? narration.currentTime
        return VStack(spacing: 8) {
            Slider(
                value: Binding(
                    get: { position },
                    set: { newValue in
                        scrubTime = newValue
                        narration.preview(at: newValue)
                    }
                ),
                in: 0...max(narration.totalDuration, 0.01),
                onEditingChanged: { editing in
                    if editing {
                        wasPlayingBeforeScrub = narration.isSpeaking
                        narration.pause()
                        narration.mode = .captions
                    } else {
                        let target = scrubTime ?? narration.currentTime
                        let atEnd = target >= narration.totalDuration - 0.05
                        scrubTime = nil
                        narration.seek(seconds: target)
                        if wasPlayingBeforeScrub, !atEnd {
                            narration.play()
                        }
                    }
                }
            )
            .tint(theme.primary)
            .disabled(narration.isPreparing || narration.totalDuration <= 0)
            .accessibilityLabel("Narration position")
            .accessibilityValue("\(formatDuration(position)) of \(formatDuration(narration.totalDuration))")

            HStack {
                Text(formatDuration(position))
                Spacer()
                Text("-\(formatDuration(max(0, narration.totalDuration - position)))")
            }
            .font(.caption2.monospacedDigit())
            .foregroundStyle(theme.textSecondary)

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

    private func formatDuration(_ seconds: TimeInterval) -> String {
        let total = Int(max(0, seconds).rounded(.down))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let remainder = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, remainder)
        }
        return String(format: "%d:%02d", minutes, remainder)
    }
}

private struct NarrationFollowView: View {
    let script: NarrationScript?
    let currentParagraphID: Int?
    let currentSentenceID: Int?
    let currentWordRange: NSRange?
    let fontSize: Double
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
                                fontSize: fontSize,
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
    let fontSize: Double
    let theme: ForumTheme

    var body: some View {
        Text(attributedText)
            .font(.system(size: fontSize, design: .serif))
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
    let fontSize: Double
    let theme: ForumTheme

    var body: some View {
        let size = 64 * ReaderTemplate.readerScale(for: fontSize)
        VStack {
            Spacer()
            Text(attributedWord)
                .font(theme.serifHeadings ? .lwDisplay(size: size) : .system(size: size, weight: .bold))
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
    let fontSize: Double
    let theme: ForumTheme

    var body: some View {
        let scale = ReaderTemplate.readerScale(for: fontSize)
        let currentSize = 22 * scale
        let nextSize = 20 * scale

        ScrollView {
            VStack(alignment: .center, spacing: 18) {
                if let current {
                    Text(attributedCurrent(current))
                        .font(theme.serifHeadings
                            ? .system(size: currentSize, weight: .semibold, design: .serif)
                            : .system(size: currentSize, weight: .bold))
                        .foregroundStyle(theme.textPrimary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 24)
                } else {
                    Text("Waiting for narration…")
                        .font(.system(size: nextSize, design: .serif))
                        .foregroundStyle(theme.textSecondary)
                }
                if let next, !next.isEmpty {
                    Text(next)
                        .font(.system(size: nextSize, design: .serif))
                        .foregroundStyle(theme.textSecondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 28)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 32)
        }
        .defaultScrollAnchor(.center)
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
