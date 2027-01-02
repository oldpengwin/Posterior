import SwiftUI

/// A quiet custom scroll bar on the article's trailing edge. Press and hold it
/// (force-touch style) to quick-scroll; while dragging, the chapters already
/// rendered in the post appear by name and the nearest one is jumped to.
struct ChapterScrubber: View {
    let chapters: [ReaderChapterController.Chapter]
    let progress: Double
    let theme: ForumTheme
    let onJump: (Int) -> Void

    @State private var isScrubbing = false
    @State private var dragFraction: Double?
    @State private var activeChapter: ReaderChapterController.Chapter?

    var body: some View {
        GeometryReader { proxy in
            let height = max(proxy.size.height, 1)
            let trackInset: CGFloat = 12
            let trackHeight = max(height - trackInset * 2, 1)
            let thumbHeight = max(24, trackHeight * 0.12)
            let shown = min(max(dragFraction ?? progress, 0), 1)
            let thumbY = trackInset + shown * max(trackHeight - thumbHeight, 0)

            ZStack(alignment: .trailing) {
                Color.clear
                    .frame(width: 30)
                    .contentShape(Rectangle())
                    // Leave the outermost strip free for the right-edge
                    // inward pull that opens the notes drawer.
                    .padding(.trailing, 22)
                    .gesture(
                        LongPressGesture(minimumDuration: 0.22)
                            .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .local))
                            .onChanged { value in
                                switch value {
                                case .second(true, let drag?):
                                    isScrubbing = true
                                    let fraction = min(max(drag.location.y / height, 0), 1)
                                    dragFraction = fraction
                                    let nearest = nearestChapter(to: fraction)
                                    if nearest?.id != activeChapter?.id {
                                        activeChapter = nearest
                                        if let nearest {
                                            onJump(nearest.id)
                                        }
                                    }
                                default:
                                    break
                                }
                            }
                            .onEnded { _ in
                                isScrubbing = false
                                dragFraction = nil
                                activeChapter = nil
                            }
                    )

                // The scroll bar itself: a hairline track and a thumb that
                // follows the current article position.
                ZStack(alignment: .top) {
                    Capsule()
                        .fill(theme.hairline)
                        .frame(width: 3)
                    Capsule()
                        .fill(theme.textSecondary.opacity(isScrubbing ? 0.9 : 0.55))
                        .frame(width: 3, height: thumbHeight)
                        .offset(y: thumbY - trackInset)
                }
                .frame(height: trackHeight)
                .padding(.vertical, trackInset)
                .padding(.trailing, 24)
                .allowsHitTesting(false)

                if isScrubbing, !chapters.isEmpty {
                    chapterPopup
                        .frame(width: 230)
                        .padding(.trailing, 56)
                        .transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .animation(.easeOut(duration: 0.15), value: isScrubbing)
    }

    private var chapterPopup: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Chapters")
                .font(.caption.weight(.semibold))
                .foregroundStyle(theme.textSecondary)
                .textCase(.uppercase)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            ScrollViewReader { reader in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(chapters) { chapter in
                            let active = chapter.id == activeChapter?.id
                            Text(chapter.title)
                                .font(.footnote.weight(active ? .semibold : .regular))
                                .foregroundStyle(active ? theme.primary : theme.textPrimary)
                                .lineLimit(2)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(
                                    active ? theme.highlight : Color.clear,
                                    in: RoundedRectangle(cornerRadius: 7)
                                )
                                .id(chapter.id)
                        }
                    }
                    .padding(.horizontal, 6)
                    .padding(.bottom, 6)
                }
                .frame(maxHeight: 260)
                .onChange(of: activeChapter?.id) { _, id in
                    guard let id else { return }
                    withAnimation(.easeOut(duration: 0.15)) {
                        reader.scrollTo(id, anchor: .center)
                    }
                }
            }
        }
        .background(theme.page)
        .overlay {
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(theme.hairline, lineWidth: 0.75)
        }
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .shadow(color: .black.opacity(0.28), radius: 16, y: 6)
    }

    private func nearestChapter(to fraction: Double) -> ReaderChapterController.Chapter? {
        chapters.min { abs($0.fraction - fraction) < abs($1.fraction - fraction) }
    }
}
