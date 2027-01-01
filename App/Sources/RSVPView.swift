import Observation
import PosteriorCore
import SwiftUI

@MainActor
@Observable
final class RSVPPlayer {
    let tokens: [RSVP.Token]
    var index = 0
    var wpm: Int
    var isPlaying = false

    @ObservationIgnored private var task: Task<Void, Never>?

    init(text: String, wpm: Int) {
        self.tokens = RSVP.tokens(from: text)
        self.wpm = RSVP.clampedWPM(wpm)
    }

    var current: RSVP.Token? {
        tokens.indices.contains(index) ? tokens[index] : nil
    }

    var progress: Double {
        guard !tokens.isEmpty else { return 0 }
        return Double(index) / Double(tokens.count)
    }

    var isFinished: Bool {
        !tokens.isEmpty && index >= tokens.count
    }

    func setWPM(_ value: Int) {
        wpm = RSVP.clampedWPM(value)
    }

    func toggle() {
        if isPlaying {
            pause()
        } else {
            play()
        }
    }

    func play() {
        guard !tokens.isEmpty else { return }
        if isFinished {
            index = 0
        }
        isPlaying = true
        startLoop()
    }

    func pause() {
        isPlaying = false
        task?.cancel()
        task = nil
    }

    func skip(by delta: Int) {
        guard !tokens.isEmpty else { return }
        let target = min(max(index + delta, 0), tokens.count - 1)
        index = target
        if isPlaying {
            task?.cancel()
            startLoop()
        }
    }

    func restart() {
        index = 0
        if isPlaying {
            task?.cancel()
            startLoop()
        }
    }

    private func startLoop() {
        task?.cancel()
        task = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, self.isPlaying, self.index < self.tokens.count else { break }
                let token = self.tokens[self.index]
                let delay = RSVP.interval(for: token, wpm: self.wpm)
                do {
                    try await Task.sleep(for: .seconds(delay))
                } catch {
                    break
                }
                guard !Task.isCancelled, self.isPlaying else { break }
                if self.index + 1 < self.tokens.count {
                    self.index += 1
                } else {
                    self.index = self.tokens.count
                    self.isPlaying = false
                    break
                }
            }
        }
    }
}

struct RSVPView: View {
    @Environment(AppEnvironment.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let document: ReaderDocument

    @State private var player: RSVPPlayer?

    var body: some View {
        let theme = document.forum.theme

        Group {
            if let player {
                content(player, theme: theme)
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(theme.page.ignoresSafeArea())
        .navigationTitle("RSVP")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Done") { dismiss() }
            }
        }
        .task {
            if player == nil {
                let text = [document.title, document.plainText].joined(separator: "\n\n")
                player = RSVPPlayer(text: text, wpm: app.settings.rsvpWPM)
            }
        }
        .onDisappear {
            player?.pause()
        }
    }

    private func content(_ player: RSVPPlayer, theme: ForumTheme) -> some View {
        VStack(spacing: 0) {
            Spacer(minLength: 24)

            wordDisplay(player, theme: theme)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 24)
                .id(player.current?.text ?? "finished")
                .transition(.opacity)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.08), value: player.index)

            Spacer(minLength: 24)

            VStack(spacing: 18) {
                ProgressView(value: min(max(player.progress, 0), 1), total: 1)
                    .tint(theme.primary)
                    .accessibilityLabel("Reading progress")

                HStack(spacing: 26) {
                    Button {
                        player.skip(by: -5)
                    } label: {
                        Image(systemName: "chevron.left.2")
                            .font(.title3)
                            .frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("Back five words")
                    .disabled(!player.isPlaying)

                    Button {
                        player.toggle()
                    } label: {
                        Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                            .font(.title2)
                            .frame(width: 64, height: 64)
                            .background(theme.primary)
                            .foregroundStyle(.white)
                            .clipShape(Circle())
                    }
                    .accessibilityLabel(player.isPlaying ? "Pause RSVP" : "Play RSVP")

                    Button {
                        player.skip(by: 5)
                    } label: {
                        Image(systemName: "chevron.right.2")
                            .font(.title3)
                            .frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("Forward five words")
                    .disabled(!player.isPlaying)
                }
                .foregroundStyle(theme.textPrimary)

                VStack(spacing: 4) {
                    HStack {
                        Text("Words per minute")
                            .font(.footnote)
                            .foregroundStyle(theme.textSecondary)
                        Spacer()
                        Text("\(player.wpm)")
                            .font(.footnote.weight(.semibold).monospacedDigit())
                            .foregroundStyle(theme.textPrimary)
                    }
                    Slider(
                        value: Binding(
                            get: { Double(player.wpm) },
                            set: { value in
                                let wpm = Int(value.rounded())
                                player.setWPM(wpm)
                                app.settings.rsvpWPM = wpm
                            }
                        ),
                        in: Double(RSVP.wpmRange.lowerBound)...Double(RSVP.wpmRange.upperBound),
                        step: 5
                    )
                    .tint(theme.primary)
                    .accessibilityLabel("Words per minute")

                    HStack {
                        Text("\(RSVP.wpmRange.lowerBound)")
                        Spacer()
                        Text("\(RSVP.wpmRange.upperBound)")
                    }
                    .font(.caption2)
                    .foregroundStyle(theme.textSecondary)
                    .monospacedDigit()
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 16)
        }
    }

    @ViewBuilder
    private func wordDisplay(_ player: RSVPPlayer, theme: ForumTheme) -> some View {
        if player.tokens.isEmpty {
            Text("Nothing to speed-read")
                .font(.lwDisplay(.title2, bold: true))
                .foregroundStyle(theme.textSecondary)
        } else if player.isFinished {
            Text("Finished")
                .font(.lwDisplay(.largeTitle, bold: true))
                .foregroundStyle(theme.textSecondary)
        } else if let token = player.current {
            Text(attributedWord(token, theme: theme))
                .font(.lwDisplay(size: 64))
                .foregroundStyle(theme.textPrimary)
                .minimumScaleFactor(0.28)
                .lineLimit(1)
                .multilineTextAlignment(.center)
                .accessibilityLabel(token.text)
        }
    }

    private func attributedWord(_ token: RSVP.Token, theme: ForumTheme) -> AttributedString {
        let characters = Array(token.text)
        guard !characters.isEmpty else { return AttributedString("") }
        let focus = min(max(token.focusIndex, 0), characters.count - 1)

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
