import Foundation
import PosteriorCore
import SwiftUI

struct NarrationView: View {
    @Environment(AppEnvironment.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var scrubTime: TimeInterval?
    @State private var wasPlayingBeforeScrub = false
    @State private var showChapters = false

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

            if !narration.chapters.isEmpty {
                chapterPickerButton(narration, theme: theme)
                    .padding(.horizontal, 20)
                    .padding(.top, narration.title.isEmpty ? 8 : 2)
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
        .sheet(isPresented: $showChapters) {
            NarrationChapterSheet()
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
        .onDisappear {
            // A scrub whose gesture never reported its end (the cover closed
            // mid-drag) must not leave the controller pinned to a preview.
            guard scrubTime != nil else { return }
            let shouldResume = wasPlayingBeforeScrub
            scrubTime = nil
            wasPlayingBeforeScrub = false
            app.narration.cancelPreview()
            if shouldResume {
                app.narration.play()
            }
        }
    }

    private func chapterPickerButton(
        _ narration: NarrationController,
        theme: ForumTheme
    ) -> some View {
        Button {
            showChapters = true
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "list.bullet.indent")
                    .font(.caption)
                    .foregroundStyle(theme.textSecondary)
                Text(narration.currentChapter?.title ?? "Chapters")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(theme.textPrimary)
                    .lineLimit(1)
                Spacer(minLength: 8)
                if let index = narration.currentChapterIndex {
                    Text("\(index + 1)/\(narration.chapters.count)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(theme.textSecondary)
                } else {
                    Text("\(narration.chapters.count)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(theme.textSecondary)
                }
                Image(systemName: "chevron.right")
                    .font(.caption2)
                    .foregroundStyle(theme.textSecondary)
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(chapterPickerAccessibilityLabel(narration))
        .accessibilityHint("Opens the chapter list")
    }

    private func chapterPickerAccessibilityLabel(_ narration: NarrationController) -> String {
        let count = narration.chapters.count
        if let title = narration.currentChapterTitle {
            return "Chapters. Current: \(title). \(count) chapter\(count == 1 ? "" : "s")."
        }
        return "Chapters. \(count) chapter\(count == 1 ? "" : "s")."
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
                    chapters: narration.chapters,
                    currentChapterID: narration.currentChapterIndex,
                    currentParagraphID: narration.currentParagraphID,
                    currentSentenceID: narration.currentSentenceID,
                    currentWordRange: narration.currentWordRange,
                    fontSize: fontSize,
                    theme: narration.forum.theme,
                    onPlayChapter: { chapterID in
                        narration.playChapter(chapterID)
                    }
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
        let duration = max(narration.totalDuration, 0.01)
        let markers = chapterMarkers(narration)
        let preview = scrubTime.flatMap { narration.scrubPreview(at: $0) }
        return VStack(spacing: 8) {
            if narration.isBuffering, !narration.isPreparing {
                HStack(spacing: 6) {
                    ProgressView()
                        .controlSize(.mini)
                    Text("Preparing this chapter…")
                        .font(.caption2)
                        .foregroundStyle(theme.textSecondary)
                    Spacer()
                }
            }

            NarrationScrubber(
                position: position,
                duration: duration,
                markers: markers,
                currentChapterID: narration.currentChapterIndex,
                isEnabled: narration.canScrub,
                theme: theme,
                onScrubStart: {
                    // Buffering toward playback still counts as playing intent,
                    // including while the scrubber is usable during preparation.
                    wasPlayingBeforeScrub = narration.isPlaying || narration.intendsToPlay
                    narration.pause()
                    narration.mode = .captions
                    let start = narration.currentTime
                    scrubTime = start
                    narration.preview(at: start)
                },
                onScrubChange: { target in
                    scrubTime = target
                    narration.preview(at: target)
                },
                onScrubEnd: { target in
                    finishScrub(narration, target: target)
                },
                onScrubCancel: {
                    cancelScrub(narration)
                },
                onChapterTap: { chapterID in
                    scrubTime = nil
                    narration.cancelPreview()
                    narration.seek(toChapterID: chapterID)
                    resumeAfterScrub(narration)
                }
            )
            .overlay(alignment: .top) {
                if let preview {
                    NarrationScrubPreviewCard(
                        preview: preview,
                        theme: theme,
                        reduceMotion: reduceMotion
                    )
                    .padding(.horizontal, 2)
                    .offset(y: -(NarrationScrubPreviewCard.height + 8))
                    .allowsHitTesting(false)
                    .transition(.opacity)
                }
            }
            .animation(
                reduceMotion ? nil : .easeOut(duration: 0.12),
                value: scrubTime != nil
            )
            .accessibilityElement()
            .accessibilityLabel("Narration position")
            .accessibilityValue(
                "\(narrationDurationText(position)) of \(narrationDurationText(narration.totalDuration))"
            )
            .accessibilityAdjustableAction { direction in
                adjustPosition(narration, direction: direction)
            }

            HStack {
                Text(narrationDurationText(position))
                Spacer()
                Text("-\(narrationDurationText(max(0, narration.totalDuration - position)))")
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
                    Image(systemName: narration.isPlaying ? "pause.fill" : "play.fill")
                        .font(.title2)
                        .frame(width: 64, height: 64)
                        .background(theme.primary)
                        .foregroundStyle(.white)
                        .clipShape(Circle())
                }
                .accessibilityLabel(narration.isPlaying ? "Pause narration" : "Play narration")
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
        .background(theme.page)
        .overlay(alignment: .top) {
            Rectangle().fill(theme.hairline).frame(height: 0.5)
        }
    }

    private func finishScrub(_ narration: NarrationController, target: TimeInterval) {
        let atEnd = target >= narration.totalDuration - 0.05
        let wasPlaying = wasPlayingBeforeScrub
        scrubTime = nil
        wasPlayingBeforeScrub = false
        narration.seek(seconds: target)
        if wasPlaying, !atEnd {
            narration.play()
        }
    }

    /// Dismisses a scrub without committing it and puts narration back in the
    /// state the user left (playing resumes, paused stays paused).
    private func cancelScrub(_ narration: NarrationController) {
        scrubTime = nil
        narration.cancelPreview()
        resumeAfterScrub(narration)
    }

    private func resumeAfterScrub(_ narration: NarrationController) {
        guard wasPlayingBeforeScrub else { return }
        wasPlayingBeforeScrub = false
        narration.play()
    }

    private func adjustPosition(
        _ narration: NarrationController,
        direction: AccessibilityAdjustmentDirection
    ) {
        guard narration.canScrub else { return }
        let step = max(5, narration.totalDuration * 0.05)
        let target: TimeInterval
        switch direction {
        case .increment:
            target = min(narration.totalDuration, narration.currentTime + step)
        case .decrement:
            target = max(0, narration.currentTime - step)
        @unknown default:
            return
        }
        let wasPlaying = narration.isPlaying || narration.intendsToPlay
        if wasPlaying {
            narration.pause()
        }
        narration.seek(seconds: target)
        if wasPlaying {
            narration.play()
        }
    }

    private func chapterMarkers(_ narration: NarrationController) -> [NarrationChapterMarker] {
        let duration = max(narration.totalDuration, 0.01)
        return narration.chapters.map { chapter in
            let fraction = min(max(narration.startTime(ofChapter: chapter) / duration, 0), 1)
            return NarrationChapterMarker(
                id: chapter.id,
                title: chapter.title,
                fraction: fraction
            )
        }
    }

    private func speedLabel(_ speed: Double) -> String {
        // "%.2g" rounds 1.25 down to "1.2"; keep the real preset value instead.
        var text = String(format: "%.2f", speed)
        while text.hasSuffix("0") { text.removeLast() }
        if text.hasSuffix(".") { text.removeLast() }
        return text + "×"
    }
}

private struct NarrationChapterMarker: Identifiable {
    let id: Int
    let title: String
    let fraction: Double
}

private struct NarrationScrubber: View {
    let position: TimeInterval
    let duration: TimeInterval
    let markers: [NarrationChapterMarker]
    let currentChapterID: Int?
    let isEnabled: Bool
    let theme: ForumTheme
    let onScrubStart: () -> Void
    let onScrubChange: (TimeInterval) -> Void
    let onScrubEnd: (TimeInterval) -> Void
    let onScrubCancel: () -> Void
    let onChapterTap: (Int) -> Void

    @State private var isTouching = false
    private let tapSlop: CGFloat = 6

    private let height: CGFloat = 58
    private let horizontalInset: CGFloat = 8

    var body: some View {
        GeometryReader { proxy in
            let width = max(proxy.size.width, 1)
            let usable = trackWidth(for: width)
            let fraction = playbackFraction
            let trackY = height - 14
            let labelIDs = visibleLabelIDs(width: width)

            ZStack(alignment: .topLeading) {
                Capsule()
                    .fill(theme.hairline)
                    .frame(width: usable, height: 6)
                    .position(x: horizontalInset + usable / 2, y: trackY)

                Capsule()
                    .fill(theme.primary)
                    .frame(width: max(0, usable * CGFloat(fraction)), height: 6)
                    .position(
                        x: horizontalInset + usable * CGFloat(fraction) / 2,
                        y: trackY
                    )

                ForEach(markers) { marker in
                    let x = horizontalInset + usable * CGFloat(marker.fraction)
                    let isCurrent = marker.id == currentChapterID
                    Rectangle()
                        .fill(isCurrent ? theme.primary : theme.textSecondary.opacity(0.55))
                        .frame(width: 1, height: 14)
                        .position(x: x, y: trackY - 7)
                    if labelIDs.contains(marker.id) {
                        Text("\(marker.id + 1)")
                            .font(.system(size: 10, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(isCurrent ? theme.primary : theme.textSecondary)
                            .position(x: x, y: 10)
                            .accessibilityHidden(true)
                    }
                }

                Circle()
                    .fill(theme.primary)
                    .frame(width: 16, height: 16)
                    .overlay(Circle().stroke(theme.page, lineWidth: 2))
                    .position(
                        x: horizontalInset + usable * CGFloat(fraction),
                        y: trackY
                    )
            }
            .frame(width: width, height: height)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        handleDragChanged(value, width: width)
                    }
                    .onEnded { value in
                        handleDragEnded(value, width: width)
                    }
            )
            .opacity(isEnabled ? 1 : 0.45)
            .allowsHitTesting(isEnabled)
        }
        .frame(height: height)
        .onChange(of: isEnabled) { _, enabled in
            guard !enabled, isTouching else { return }
            isTouching = false
            onScrubCancel()
        }
    }

    private var playbackFraction: Double {
        guard duration > 0 else { return 0 }
        return min(max(position / duration, 0), 1)
    }

    private func trackWidth(for width: CGFloat) -> CGFloat {
        max(width - horizontalInset * 2, 1)
    }

    private func time(at x: CGFloat, width: CGFloat) -> TimeInterval {
        let usable = trackWidth(for: width)
        let fraction = Double(min(max((x - horizontalInset) / usable, 0), 1))
        return duration * fraction
    }

    private func markerX(_ marker: NarrationChapterMarker, width: CGFloat) -> CGFloat {
        horizontalInset + trackWidth(for: width) * CGFloat(marker.fraction)
    }

    private func handleDragChanged(_ value: DragGesture.Value, width: CGFloat) {
        // Begin on touch-down, not after a movement threshold, so holding the
        // bar alone shows the preview at the target position.
        if !isTouching {
            isTouching = true
            onScrubStart()
        }
        onScrubChange(time(at: value.location.x, width: width))
    }

    private func handleDragEnded(_ value: DragGesture.Value, width: CGFloat) {
        let target = time(at: value.location.x, width: width)
        guard isTouching else {
            // Defensive: a gesture that ended without any change still seeks.
            onScrubStart()
            onScrubChange(target)
            onScrubEnd(target)
            return
        }
        isTouching = false
        let moved = abs(value.location.x - value.startLocation.x) > tapSlop
        if !moved, let marker = nearestMarker(to: value.startLocation.x, width: width) {
            onChapterTap(marker.id)
        } else {
            onScrubEnd(target)
        }
    }

    /// A tap within 22pt of a tick hits that chapter; the whole 58pt-tall band
    /// is the gesture surface, so the marker target is larger than 44pt.
    private func nearestMarker(
        to x: CGFloat,
        width: CGFloat
    ) -> NarrationChapterMarker? {
        var best: (marker: NarrationChapterMarker, distance: CGFloat)?
        for marker in markers {
            let distance = abs(markerX(marker, width: width) - x)
            guard distance <= 22 else { continue }
            if best == nil || distance < best!.distance {
                best = (marker, distance)
            }
        }
        return best?.marker
    }

    /// Keep the current chapter's label visible and show other labels only
    /// where they will not collide, so a book with many chapters stays legible.
    private func visibleLabelIDs(width: CGFloat) -> Set<Int> {
        var chosen: [(x: CGFloat, id: Int)] = []
        if let currentChapterID,
           let current = markers.first(where: { $0.id == currentChapterID }) {
            chosen.append((markerX(current, width: width), current.id))
        }
        for marker in markers.sorted(by: { $0.fraction < $1.fraction })
        where marker.id != currentChapterID {
            let x = markerX(marker, width: width)
            if chosen.allSatisfy({ abs($0.x - x) >= 24 }) {
                chosen.append((x, marker.id))
            }
        }
        return Set(chosen.map(\.id))
    }
}

/// The compact "mini captions" card that floats above the duration bar while
/// the listener holds it. It scrolls the marked-up script around the target
/// and only shows chapter marks that already exist in the narration plan.
private struct NarrationScrubPreviewCard: View {
    let preview: NarrationScrubPreview
    let theme: ForumTheme
    let reduceMotion: Bool

    static let height: CGFloat = 186

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if preview.chapterCount > 0 {
                chapterHeader
                    .padding(.horizontal, 12)
                    .padding(.top, 9)
                    .padding(.bottom, 7)
                Rectangle()
                    .fill(theme.hairline)
                    .frame(height: 0.5)
            }

            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(preview.rows) { row in
                            rowView(row)
                                .id(row.id)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .onAppear {
                    guard let focus = preview.focusRowID else { return }
                    proxy.scrollTo(focus, anchor: .center)
                }
                .onChange(of: preview.focusRowID) { _, focus in
                    guard let focus else { return }
                    if reduceMotion {
                        proxy.scrollTo(focus, anchor: .center)
                    } else {
                        withAnimation(.easeOut(duration: 0.12)) {
                            proxy.scrollTo(focus, anchor: .center)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: Self.height)
        .background(theme.paper, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(theme.hairline, lineWidth: 0.5)
        }
        .shadow(color: .black.opacity(0.16), radius: 10, y: 4)
        .accessibilityHidden(true)
    }

    private var chapterHeader: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: "bookmark.fill")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(theme.primary)
            if let ordinal = preview.chapterOrdinal {
                Text("Chapter \(ordinal) of \(preview.chapterCount)")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(theme.primary)
                if let title = preview.chapterTitle, !title.isEmpty {
                    Text(title)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(theme.textPrimary)
                        .lineLimit(1)
                }
            } else {
                Text("From the beginning")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(theme.textSecondary)
            }
            Spacer(minLength: 0)
        }
    }

    private func rowView(_ row: NarrationScrubPreview.Row) -> some View {
        let isFocus = row.id == preview.focusRowID
        return VStack(alignment: .leading, spacing: 2) {
            if row.isSectionStart, let ordinal = row.chapterOrdinal {
                HStack(spacing: 4) {
                    Rectangle()
                        .fill(theme.primary)
                        .frame(width: 2, height: 9)
                    Text("Chapter \(ordinal)")
                        .font(.system(size: 9, weight: .semibold))
                        .textCase(.uppercase)
                        .foregroundStyle(theme.primary)
                }
            }
            Text(row.text)
                .font(row.isHeading ? .caption.weight(.semibold) : .caption)
                .foregroundStyle(isFocus ? theme.textPrimary : theme.textSecondary)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(isFocus ? theme.highlight : Color.clear)
        }
        .overlay(alignment: .leading) {
            if row.isHeading {
                Rectangle()
                    .fill(theme.primary.opacity(0.7))
                    .frame(width: 2)
                    .padding(.vertical, 4)
            }
        }
    }
}

private struct NarrationChapterSheet: View {
    @Environment(AppEnvironment.self) private var app
    @Environment(\.dismiss) private var dismiss

    private var narration: NarrationController { app.narration }
    private var theme: ForumTheme { app.narration.forum.theme }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    Text(summary)
                        .font(.footnote)
                        .foregroundStyle(theme.textSecondary)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 12)

                    if hasLead {
                        chapterRow(
                            title: "From the beginning",
                            detail: "Title and introduction",
                            isCurrent: narration.currentChapterIndex == nil,
                            action: {
                                narration.playFromBeginning()
                                dismiss()
                            }
                        )
                    }

                    ForEach(narration.chapters) { chapter in
                        chapterRow(
                            title: chapter.title,
                            detail: "Chapter \(chapter.id + 1) · \(narrationDurationText(narration.duration(ofChapter: chapter)))",
                            isCurrent: narration.currentChapterIndex == chapter.id,
                            action: {
                                narration.playChapter(chapter.id)
                                dismiss()
                            }
                        )
                    }
                }
                .padding(.bottom, 24)
            }
            .background(theme.page.ignoresSafeArea())
            .navigationTitle("Chapters")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private var summary: String {
        let count = narration.chapters.count
        let total = narrationDurationText(narration.totalDuration)
        return "\(count) chapter\(count == 1 ? "" : "s") · \(total) total"
    }

    private var hasLead: Bool {
        guard let first = narration.chapters.first else { return false }
        return first.chunkRange.lowerBound > 0
    }

    private func chapterRow(
        title: String,
        detail: String,
        isCurrent: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.body.weight(.medium))
                        .foregroundStyle(theme.textPrimary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(theme.textSecondary)
                }
                Spacer(minLength: 8)
                if isCurrent {
                    Image(systemName: "speaker.wave.2.fill")
                        .font(.caption)
                        .foregroundStyle(theme.primary)
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(theme.hairline)
                .frame(height: 0.5)
                .padding(.leading, 20)
        }
    }
}

private struct NarrationFollowView: View {
    let script: NarrationScript?
    let chapters: [NarrationChapter]
    let currentChapterID: Int?
    let currentParagraphID: Int?
    let currentSentenceID: Int?
    let currentWordRange: NSRange?
    let fontSize: Double
    let theme: ForumTheme
    let onPlayChapter: (Int) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var snap = NarrationChapterScrollSnap()

    private var headings: [Int: NarrationChapter] {
        Dictionary(
            chapters.map { ($0.headingParagraphIndex, $0) },
            uniquingKeysWith: { first, _ in first }
        )
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                // Eager rather than lazy: `scrollTo` can fail to resolve an id
                // that has not been laid out yet. A chapter heading far below
                // the viewport used to be unrealised when the snap fired, so
                // the jump was silently dropped and the edge-triggered state
                // machine never retried for that chapter. The narration script
                // is a single article, so laying out all paragraphs is bounded.
                VStack(alignment: .leading, spacing: 18) {
                    if let script {
                        ForEach(script.paragraphs) { paragraph in
                            if let chapter = headings[paragraph.id] {
                                Button {
                                    onPlayChapter(chapter.id)
                                } label: {
                                    NarrationHeadingText(
                                        paragraph: paragraph,
                                        level: chapter.level,
                                        currentSentenceID: currentSentenceID,
                                        currentWordRange: currentWordRange,
                                        fontSize: fontSize,
                                        theme: theme
                                    )
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityHint("Plays narration from this chapter")
                                .id(paragraph.id)
                            } else {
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
                }
                .padding(.horizontal, 20)
                .padding(.top, 4)
                .padding(.bottom, 28)
            }
            .onAppear {
                snap.prime(chapterID: currentChapterID)
                if let currentParagraphID {
                    // Appearing at a chapter heading is a chapter start; show
                    // it at the top. Appearing mid-chapter still follows the
                    // current paragraph without yanking to the section start.
                    if let chapter = headings[currentParagraphID] {
                        proxy.scrollTo(chapter.headingParagraphIndex, anchor: .top)
                    } else {
                        proxy.scrollTo(currentParagraphID, anchor: .center)
                    }
                }
            }
            .onChange(of: currentChapterID) { _, newValue in
                let action = snap.update(chapterID: newValue, now: now)
                guard action == .snap,
                      let newValue,
                      let chapter = chapters.first(where: { $0.id == newValue }) else {
                    return
                }
                scroll(proxy, to: chapter.headingParagraphIndex, anchor: .top)
            }
            .onChange(of: currentParagraphID) { _, newValue in
                guard let newValue else { return }
                // A heading paragraph is a chapter start. Snapping here as
                // well as on the chapter notification keeps the fetch-up
                // reliable whichever value lands first, and still snaps when
                // the chapter is unchanged (for example after seeking back to
                // a heading inside the same chapter).
                if let chapter = headings[newValue] {
                    snap.update(chapterID: chapter.id, now: now)
                    scroll(proxy, to: chapter.headingParagraphIndex, anchor: .top)
                    return
                }
                switch snap.followAction(at: now) {
                case .snap:
                    // The entry hold is over. Re-assert the chapter start once
                    // before smooth paragraph tracking resumes. This recovers
                    // the heading after a manual scroll or a missed initial
                    // jump, instead of letting smooth tracking replace it.
                    guard let chapterID = snap.chapterID,
                          let chapter = chapters.first(where: { $0.id == chapterID }) else {
                        scroll(proxy, to: newValue, anchor: .center)
                        return
                    }
                    scroll(proxy, to: chapter.headingParagraphIndex, anchor: .top)
                case .hold:
                    return
                case .follow:
                    scroll(proxy, to: newValue, anchor: .center)
                }
            }
        }
    }

    private var now: TimeInterval {
        // Monotonic: a wall-clock adjustment must not lengthen or shorten the
        // chapter hold.
        ProcessInfo.processInfo.systemUptime
    }

    private func scroll(
        _ proxy: ScrollViewProxy,
        to id: Int,
        anchor: UnitPoint
    ) {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.3)) {
            proxy.scrollTo(id, anchor: anchor)
        }
    }
}

private func narrationAttributedParagraphText(
    paragraph: NarrationParagraph,
    currentSentenceID: Int?,
    currentWordRange: NSRange?,
    theme: ForumTheme
) -> AttributedString {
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

private struct NarrationHeadingText: View {
    let paragraph: NarrationParagraph
    let level: Int
    let currentSentenceID: Int?
    let currentWordRange: NSRange?
    let fontSize: Double
    let theme: ForumTheme

    var body: some View {
        Text(attributedText)
            .font(headingFont)
            .foregroundStyle(theme.textPrimary)
            .lineSpacing(4)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 6)
            .accessibilityAddTraits(.isHeader)
    }

    private var headingFont: Font {
        let scale = ReaderTemplate.readerScale(for: fontSize)
        let base = CGFloat(19 * scale)
        let size: CGFloat
        switch level {
        case 1: size = base * 1.4
        case 2: size = base * 1.28
        case 3: size = base * 1.18
        default: size = base * 1.1
        }
        if theme.serifHeadings {
            return .lwDisplay(size: size, bold: true)
        }
        return .system(size: size, weight: .bold)
    }

    private var attributedText: AttributedString {
        narrationAttributedParagraphText(
            paragraph: paragraph,
            currentSentenceID: currentSentenceID,
            currentWordRange: currentWordRange,
            theme: theme
        )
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
            .font(AppTypography.reading(size: fontSize))
            .foregroundStyle(theme.textPrimary)
            .lineSpacing(5)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var attributedText: AttributedString {
        narrationAttributedParagraphText(
            paragraph: paragraph,
            currentSentenceID: currentSentenceID,
            currentWordRange: currentWordRange,
            theme: theme
        )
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
                .font(theme.serifHeadings ? .lwDisplay(size: size) : AppTypography.reading(size: size, weight: .bold))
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
                            ? AppTypography.reading(size: currentSize, weight: .semibold)
                            : .system(size: currentSize, weight: .bold))
                        .foregroundStyle(theme.textPrimary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 24)
                } else {
                    Text("Waiting for narration…")
                        .font(AppTypography.reading(size: nextSize))
                        .foregroundStyle(theme.textSecondary)
                }
                if let next, !next.isEmpty {
                    Text(next)
                        .font(AppTypography.reading(size: nextSize))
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

func narrationDurationText(_ seconds: TimeInterval) -> String {
    let total = Int(max(0, seconds).rounded(.down))
    let hours = total / 3600
    let minutes = (total % 3600) / 60
    let remainder = total % 60
    if hours > 0 {
        return String(format: "%d:%02d:%02d", hours, minutes, remainder)
    }
    return String(format: "%d:%02d", minutes, remainder)
}

