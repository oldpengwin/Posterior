import SwiftUI

/// The persistent "something is still reading" bar. On iOS 26.1+ it is the
/// native tab-view bottom accessory; older systems use the safe-area fallback
/// in `RootView`.
struct NarrationMiniPlayer: View {
    @Environment(AppEnvironment.self) private var app
    let open: () -> Void

    var body: some View {
        let narration = app.narration
        let theme = narration.forum.theme

        HStack(spacing: 10) {
            Button(action: open) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(narration.title.isEmpty ? "Now Playing" : narration.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(theme.textPrimary)
                        .lineLimit(1)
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
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Open Now Playing")

            if narration.isPreparing {
                ProgressView()
                    .controlSize(.small)
            } else {
                Button {
                    narration.toggle()
                } label: {
                    Image(systemName: narration.isPlaying ? "pause.fill" : "play.fill")
                        .frame(width: 40, height: 40)
                }
                .accessibilityLabel(narration.isPlaying ? "Pause narration" : "Play narration")
            }

            Button {
                narration.stop()
            } label: {
                Image(systemName: "xmark")
                    .font(.caption.weight(.semibold))
                    .frame(width: 36, height: 36)
            }
            .accessibilityLabel("Stop narration")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }
}
