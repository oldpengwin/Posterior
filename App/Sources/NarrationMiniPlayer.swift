import SwiftUI

/// The persistent "something is still reading" bar. On iOS 26.1+ it is the
/// native tab-view bottom accessory; older systems use the safe-area fallback
/// in `RootView`.
///
/// All transport state comes from `NarrationController`: the mini player never
/// keeps its own playing flag, so the Now Playing lock-screen controls, the
/// full Now Playing screen, and this bar cannot disagree.
struct NarrationMiniPlayer: View {
    @Environment(AppEnvironment.self) private var app
    let open: () -> Void

    var body: some View {
        let narration = app.narration
        if narration.isActive {
            let theme = narration.forum.theme
            HStack(spacing: 8) {
                Button(action: open) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(narration.title.isEmpty ? "Now Playing" : narration.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(theme.textPrimary)
                            .lineLimit(1)
                        status(narration, theme: theme)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(
                    narration.title.isEmpty
                        ? "Open Now Playing"
                        : "Open Now Playing: \(narration.title)"
                )
                .accessibilityValue(
                    "\(narrationDurationText(narration.currentTime)) of \(narrationDurationText(narration.totalDuration))"
                )

                if narration.isPreparing {
                    ProgressView()
                        .controlSize(.small)
                        .frame(width: 44, height: 44)
                        .accessibilityLabel("Preparing narration")
                } else {
                    Button {
                        narration.toggle()
                    } label: {
                        Image(systemName: narration.isPlaying ? "pause.fill" : "play.fill")
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(!narration.canPlay)
                    .accessibilityLabel(narration.isPlaying ? "Pause narration" : "Play narration")
                }

                Button {
                    narration.stop()
                } label: {
                    Image(systemName: "xmark")
                        .font(.caption.weight(.semibold))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Stop narration")
            }
            .foregroundStyle(theme.textPrimary)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
        }
    }

    @ViewBuilder
    private func status(_ narration: NarrationController, theme: ForumTheme) -> some View {
        if narration.isPreparing {
            Text("Preparing narration…")
                .font(.caption2)
                .foregroundStyle(theme.textSecondary)
        } else if narration.isBuffering {
            Text("Preparing this chapter…")
                .font(.caption2)
                .foregroundStyle(theme.textSecondary)
        } else {
            ProgressView(value: max(0, min(1, narration.progress)), total: 1)
                .tint(theme.primary)
                .accessibilityHidden(true)
        }
    }
}
