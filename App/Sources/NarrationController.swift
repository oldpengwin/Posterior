import AVFoundation
import Foundation
import MediaPlayer
import Observation
import PosteriorCore

enum ListeningMode: String, CaseIterable, Hashable, Identifiable, Sendable {
    case follow
    case focus
    case captions

    var id: String { rawValue }

    var title: String {
        switch self {
        case .follow: return "Text"
        case .focus: return "Focus"
        case .captions: return "Captions"
        }
    }
}

/// Owns the process-wide `AVAudioSession` for the two independent in-app
/// players: narration and reading noise.
///
/// Both players share one session, and `AVAudioSession` has exactly one
/// category/mode/options configuration. Two rules follow:
///
/// 1. Only this coordinator may call `setActive(false)`, and only when neither
///    owner is alive. The old code deactivated the session when narration
///    finished, opened another post, or even when the noise type was changed,
///    which cut off the other player.
/// 2. The category is never reconfigured while the noise loop is live. The
///    session is configured as narration's ducking voice session whenever
///    either owner is active, so joining the two players never needs a
///    mid-playback category change. The only exception is the moment noise
///    starts, before its player exists, when a paused narration's released
///    ducking is restored for the new noise owner.
///
/// The consequence is deliberate: Apple Music is ducked while reading noise
/// runs (noise shares narration's session), and pausing narration with noise
/// playing keeps the duck until the noise ends. That keeps the user's noise
/// alive instead of trading its playback for a category change.
@MainActor
enum AppAudioSessionCoordinator {
    private enum Configuration: Equatable {
        case idle
        case narration(ducking: Bool)
    }

    private static var narrationOwned = false
    private static var noiseOwned = false
    private static var narrationDucksOthers = false
    private static var appliedConfiguration: Configuration = .idle

    /// Narration is starting or resuming. `.duckOthers` is the existing
    /// behaviour: Apple Music keeps playing at a lower level under the voice.
    @discardableResult
    static func narrationDidStart() -> Bool {
        narrationOwned = true
        narrationDucksOthers = true
        return apply()
    }

    /// Narration is paused for the user (or an interruption). Release the duck
    /// when no live player needs the session; while noise is playing the duck
    /// stays so the shared configuration never changes underneath it.
    static func narrationDidPause() {
        guard narrationOwned else { return }
        narrationDucksOthers = false
        _ = apply()
    }

    /// Narration is finished, stopped, or replaced by another article. Reading
    /// noise, if the user owns it, keeps the session alive.
    static func narrationDidStop() {
        guard narrationOwned else { return }
        narrationOwned = false
        narrationDucksOthers = false
        _ = apply()
    }

    @discardableResult
    static func noiseDidStart() -> Bool {
        noiseOwned = true
        return apply(allowingCategoryChange: true)
    }

    /// The noise loop ended (user stop, type change failure, timer expiry).
    /// Narration, if still playing, keeps the session alive.
    static func noiseDidStop() {
        guard noiseOwned else { return }
        noiseOwned = false
        _ = apply()
    }

    private static func desiredConfiguration() -> Configuration {
        if narrationOwned {
            return .narration(ducking: narrationDucksOthers || noiseOwned)
        }
        if noiseOwned {
            // Noise runs in the same voice/duck configuration narration uses,
            // so a narrator joining later never forces a category change while
            // the noise player is live.
            return .narration(ducking: true)
        }
        return .idle
    }

    /// Applies the configuration and reactivates a system-deactivated session
    /// (for example after an interruption) on resume. Category changes are
    /// skipped when the configuration is already in force, and while a live
    /// noise loop owns the session (except at the moment it is being started,
    /// before its player exists).
    @discardableResult
    private static func apply(allowingCategoryChange: Bool = false) -> Bool {
        let desired = desiredConfiguration()
        let session = AVAudioSession.sharedInstance()
        do {
            if desired != appliedConfiguration {
                if noiseOwned, !allowingCategoryChange {
                    return true
                }
                switch desired {
                case .idle:
                    try session.setActive(false, options: .notifyOthersOnDeactivation)
                case .narration(let ducking):
                    let options: AVAudioSession.CategoryOptions = ducking
                        ? [.duckOthers]
                        : [.mixWithOthers]
                    try session.setCategory(
                        .playback,
                        mode: .spokenAudio,
                        options: options
                    )
                    try session.setActive(true)
                }
                appliedConfiguration = desired
            } else if desired != .idle {
                try session.setActive(true)
            }
            return true
        } catch {
            return false
        }
    }
}

@MainActor
@Observable
final class NarrationController: NSObject, AVAudioPlayerDelegate {
    var title = ""
    var author = ""
    var documentID: String?
    var forum: Forum = .lessWrong
    var script: NarrationScript?
    var mode: ListeningMode = .follow

    /// Real heading chapters. Empty for an article with no headings, so chapter
    /// UI and markers have nothing to show in that case.
    var chapters: [NarrationChapter] = []

    var isPreparing = false
    var isSpeaking = false
    var isPaused = false
    var isFinished = false
    /// The chunk under the play head is being synthesized (either the first
    /// chunk, the next one, or a chapter the user jumped to).
    var isBuffering = false
    var currentSentenceID: Int?
    var currentParagraphID: Int?
    var currentWordRange: NSRange?
    var currentWordText: String?
    var progress: Double = 0
    var currentTime: TimeInterval = 0
    var totalDuration: TimeInterval = 0
    var errorMessage: String?

    @ObservationIgnored private let settings: SettingsStore
    @ObservationIgnored private var plan: NarrationPlan?
    @ObservationIgnored private var chunks: [NarrationChunk] = []
    @ObservationIgnored private var readTimeMinutes: Int?
    @ObservationIgnored private var renderedChunks: [Int: RenderedChunk] = [:]
    @ObservationIgnored private var failedChunks: Set<Int> = []
    @ObservationIgnored private var chunkEstimates: [TimeInterval] = []
    @ObservationIgnored private var renderQueue: [Int] = []
    @ObservationIgnored private var renderTask: Task<Void, Never>?
    @ObservationIgnored private var renderingChunkIndex: Int?
    @ObservationIgnored private var isRenderSuspended = false
    @ObservationIgnored private let renderLookahead = 2
    @ObservationIgnored private var renderEpoch = 0
    @ObservationIgnored private var activeVoiceIdentifier: String?
    @ObservationIgnored private var activeSpeed: Double = 1
    @ObservationIgnored private var activePitch: Double = 1
    @ObservationIgnored private var audioPlayer: AVAudioPlayer?
    @ObservationIgnored private var playerChunkIndex: Int?
    @ObservationIgnored private var timeline: NarrationTimeline?
    @ObservationIgnored private var currentChunkIndex = 0
    @ObservationIgnored private var currentPositionInChunk: TimeInterval = 0
    /// While the user holds the duration bar, `currentTime` represents this
    /// target instead of the paused player's position. Background renders can
    /// rebuild the timeline during a drag; they must keep the preview, not
    /// snap back to where the audio was paused.
    @ObservationIgnored private var previewTime: TimeInterval?
    @ObservationIgnored private var wantsPlayback = false
    @ObservationIgnored private var pendingResume: PendingResume?
    @ObservationIgnored private var progressTask: Task<Void, Never>?
    @ObservationIgnored private var interruptionObserver: NSObjectProtocol?
    @ObservationIgnored private var remoteTokens: [Any] = []
    @ObservationIgnored private var resumeAfterInterruption = false
    @ObservationIgnored private var isSessionActive = false

    private struct RenderedChunk {
        let fileURL: URL
        let duration: TimeInterval
    }

    private struct PendingResume {
        let sentenceID: Int
        let fraction: Double
    }

    init(settings: SettingsStore) {
        self.settings = settings
        super.init()
        setupRemoteCommands()
        observeInterruptions()
        ensureProgressTicker()
    }

    var currentSentenceText: String? {
        guard let script, let currentSentenceID else { return nil }
        return script.sentence(withID: currentSentenceID)?.text
    }

    var currentSentenceIndex: Int? {
        guard let script, let currentSentenceID else { return nil }
        return script.sentences.firstIndex { $0.id == currentSentenceID }
    }

    var totalSentenceCount: Int {
        script?.totalSentenceCount ?? 0
    }

    var canPlay: Bool {
        script != nil && !isPreparing && !chunks.isEmpty
    }

    var isActive: Bool {
        script != nil && (isPreparing || isSpeaking || isPaused || isBuffering)
    }

    /// Whether the play/pause control should show the pause glyph. Buffering
    /// toward a play intent counts as playing so the user can cancel it.
    var isPlaying: Bool {
        isSpeaking || (isBuffering && !isPaused)
    }

    /// Playback was asked for and has not been cancelled by the user. This is
    /// true while the first chunk is still being synthesized, which is why the
    /// scrubber restores playback after a drag even when no sound is audible yet.
    var intendsToPlay: Bool {
        wantsPlayback
    }

    /// The duration bar is usable as soon as there is a timeline. Preparation
    /// and chunk synthesis are not reasons to lock the bar: the controller
    /// supports seeking to an estimated chunk and starting it when it renders.
    var canScrub: Bool {
        script != nil && totalDuration > 0
    }

    var nextSentenceText: String? {
        guard let script, let currentSentenceID else { return nil }
        return script.nextSentence(after: currentSentenceID)?.text
    }

    /// The chapter containing the current global position, or nil in the
    /// title/byline lead and in an article with no headings.
    var currentChapterIndex: Int? {
        guard let plan, let timeline else { return nil }
        let chunkIndex = timeline.chunkIndex(at: currentTime) ?? currentChunkIndex
        guard plan.chunks.indices.contains(chunkIndex) else { return nil }
        return plan.chunks[chunkIndex].chapterIndex
    }

    var currentChapter: NarrationChapter? {
        guard let index = currentChapterIndex, chapters.indices.contains(index) else {
            return nil
        }
        return chapters[index]
    }

    var currentChapterTitle: String? {
        currentChapter?.title
    }

    func open(document: ReaderDocument, startPlaying: Bool) {
        if documentID == document.id, script != nil {
            if isPreparing {
                wantsPlayback = wantsPlayback || startPlaying
                if startPlaying {
                    isPaused = false
                    isRenderSuspended = false
                    ensureRendering()
                }
                return
            }
            if startPlaying, !isSpeaking {
                play()
            }
            return
        }

        haltPlayback()
        title = document.title
        author = document.author
        documentID = document.id
        forum = document.forum
        readTimeMinutes = document.readTimeMinutes

        let nextPlan = NarrationPlanner.plan(
            title: document.title,
            author: document.author,
            bodyHTML: document.bodyHTML,
            plainText: document.plainText
        )
        guard !nextPlan.script.sentences.isEmpty else {
            script = nil
            errorMessage = "This article has no text to read aloud."
            return
        }

        plan = nextPlan
        script = nextPlan.script
        chunks = nextPlan.chunks
        chapters = nextPlan.chapters
        currentSentenceID = nextPlan.script.sentences.first?.id
        currentParagraphID = nextPlan.script.sentences.first?.paragraphIndex
        currentWordRange = nil
        currentWordText = nil
        currentChunkIndex = 0
        currentPositionInChunk = 0
        currentTime = 0
        progress = 0
        isFinished = false
        isPaused = false
        isSpeaking = false
        isPreparing = true
        isBuffering = false
        errorMessage = nil
        pendingResume = nil
        wantsPlayback = startPlaying

        activeVoiceIdentifier = settings.speechVoiceIdentifier
        activeSpeed = settings.speechSpeed
        activePitch = settings.speechPitch
        chunkEstimates = NarrationEstimate.chunkDurations(
            plan: nextPlan,
            readTimeMinutes: document.readTimeMinutes,
            speed: activeSpeed
        )
        rebuildTimeline()
        rebuildRenderQueue(prioritizing: 0)
        ensureRendering()
        updateNowPlaying()
    }

    func play() {
        // A press from the mini-player, lock screen, or a scrub interruption
        // commits the paused audio position, never a stale drag preview.
        if previewTime != nil {
            cancelPreview()
        }
        guard let plan, !plan.chunks.isEmpty else {
            if script == nil {
                errorMessage = "This article is not ready yet."
            } else if isPreparing {
                wantsPlayback = true
                isPaused = false
            } else {
                errorMessage = "Narration is not ready yet."
            }
            return
        }
        isRenderSuspended = false
        if isPreparing {
            wantsPlayback = true
            isPaused = false
            ensureRendering()
            return
        }
        if isFinished || isAtEnd {
            resetToStart()
        }
        wantsPlayback = true
        isFinished = false

        if renderedChunks[currentChunkIndex] != nil {
            isBuffering = false
            if !startCurrentPlayer() {
                updateNowPlaying()
            }
            ensureRendering()
            return
        }

        isSpeaking = false
        isPaused = false
        isBuffering = true
        if failedChunks.contains(currentChunkIndex) {
            failedChunks.remove(currentChunkIndex)
            errorMessage = nil
        }
        if isSessionActive {
            releaseDuckingWhilePaused()
        }
        requestRender(of: currentChunkIndex)
        updateNowPlaying()
    }

    func pause() {
        guard isSpeaking || isBuffering || isPreparing else { return }
        wantsPlayback = false
        isRenderSuspended = true
        if isSpeaking, let audioPlayer {
            audioPlayer.pause()
        }
        isSpeaking = false
        isPaused = true
        if isPreparing {
            updateNowPlaying()
            return
        }
        capturePositionFromPlayer()
        refreshCurrentTimeFromChunk()
        updateTimeline(at: currentTime)
        if isSessionActive {
            releaseDuckingWhilePaused()
        }
        updateNowPlaying()
    }

    func toggle() {
        if isPlaying {
            pause()
        } else {
            play()
        }
    }

    func stop() {
        haltPlayback()
        title = ""
        author = ""
        documentID = nil
        script = nil
        currentSentenceID = nil
        currentParagraphID = nil
        currentWordRange = nil
        currentWordText = nil
        mode = .follow
    }

    func nextSentence() {
        guard let script, let currentSentenceID,
              let next = script.nextSentence(after: currentSentenceID) else {
            finishPlayback()
            return
        }
        seekToSentence(next)
    }

    func previousSentence() {
        guard let script else { return }
        let current = currentSentenceID.flatMap { script.sentence(withID: $0) }
        let target = current.flatMap { script.previousSentence(before: $0.id) }
            ?? script.sentences.first
        guard let target else { return }
        seekToSentence(target)
    }

    func seek(seconds: TimeInterval) {
        previewTime = nil
        guard let plan, !plan.chunks.isEmpty, totalDuration > 0 else { return }
        let target = NarrationTimeline.clampedScrubTime(seconds, duration: totalDuration)
        if target >= totalDuration - 0.05 {
            wantsPlayback = false
            finishPlayback()
            return
        }
        guard let index = timeline?.chunkIndex(at: target) else { return }
        let start = timeline?.chunkStart(at: index) ?? 0
        seek(toChunk: index, offset: target - start)
    }

    /// Updates the visible sentence and word while the scrubber is dragged,
    /// without moving the audio until the drag ends. The preview is stored
    /// separately from the paused chunk position so a timeline rebuild during
    /// the drag cannot snap the visible position back to the audio.
    func preview(at seconds: TimeInterval) {
        guard totalDuration > 0 else { return }
        let target = NarrationTimeline.clampedScrubTime(seconds, duration: totalDuration)
        previewTime = target
        currentTime = target
        progress = totalDuration > 0 ? min(max(target / totalDuration, 0), 1) : 0
        updateTimeline(at: target)
    }

    /// Dismisses a scrub preview without seeking and returns the visible
    /// position to the audio player. Used when a touch turns out to be a
    /// chapter tap or the scrub gesture is cancelled.
    func cancelPreview() {
        guard previewTime != nil else { return }
        previewTime = nil
        capturePositionFromPlayer()
        refreshCurrentTimeFromChunk()
        updateTimeline(at: currentTime)
        updateNowPlaying()
    }

    /// The compact caption window for a scrub target. The lookup uses the same
    /// real chapters and sentence timing the Now Playing view uses; an article
    /// without real headings returns no section marks.
    func scrubPreview(at seconds: TimeInterval) -> NarrationScrubPreview? {
        guard let script, let timeline, totalDuration > 0 else { return nil }
        let target = NarrationTimeline.clampedScrubTime(seconds, duration: totalDuration)
        return timeline.scrubPreview(at: target, script: script, chapters: chapters)
    }

    /// Jump to a chapter and play from its heading. The chunk may still be
    /// estimated/synthesizing; the controller seeks to the estimated position
    /// immediately and starts audio when the chunk is ready.
    func playChapter(_ chapterID: Int) {
        guard let chapter = chapters.first(where: { $0.id == chapterID }),
              chunks.indices.contains(chapter.chunkRange.lowerBound) else {
            return
        }
        wantsPlayback = true
        isPaused = false
        seek(toChunk: chapter.chunkRange.lowerBound, offset: 0)
    }

    /// Seek to a chapter without changing whether narration is playing.
    func seek(toChapterID chapterID: Int) {
        guard let chapter = chapters.first(where: { $0.id == chapterID }),
              chunks.indices.contains(chapter.chunkRange.lowerBound) else {
            return
        }
        seek(toChunk: chapter.chunkRange.lowerBound, offset: 0)
    }

    func playFromBeginning() {
        guard !chunks.isEmpty else { return }
        wantsPlayback = true
        isPaused = false
        seek(toChunk: 0, offset: 0)
    }

    /// Current global start of a chapter, using real chunk durations where they
    /// exist and estimates elsewhere.
    func startTime(ofChapter chapter: NarrationChapter) -> TimeInterval {
        guard let timeline else { return 0 }
        return timeline.chunkStart(at: chapter.chunkRange.lowerBound)
    }

    /// Current duration of a chapter, real chunks plus estimated chunks.
    func duration(ofChapter chapter: NarrationChapter) -> TimeInterval {
        chapter.chunkRange.reduce(0) { total, index in
            total + chunkDuration(for: index)
        }
    }

    func reconfigureIfNeeded() {
        guard let plan, !plan.chunks.isEmpty else { return }
        let voice = settings.speechVoiceIdentifier
        let speed = settings.speechSpeed
        let pitch = settings.speechPitch
        guard activeVoiceIdentifier != voice
            || abs(activeSpeed - speed) > 0.0001
            || abs(activePitch - pitch) > 0.0001 else { return }

        previewTime = nil
        capturePositionFromPlayer()
        refreshCurrentTimeFromChunk()
        updateTimeline(at: currentTime)
        let resume = pendingResume ?? currentResume()
        let wasPlaying = wantsPlayback || isSpeaking
        let wasPaused = isPaused
        let wasFinished = isFinished

        renderTask?.cancel()
        renderTask = nil
        renderingChunkIndex = nil
        renderEpoch += 1
        stopCurrentPlayer()
        deleteRenderedChunks()
        failedChunks.removeAll()
        pendingResume = nil

        activeVoiceIdentifier = voice
        activeSpeed = speed
        activePitch = pitch
        chunkEstimates = NarrationEstimate.chunkDurations(
            plan: plan,
            readTimeMinutes: readTimeMinutes,
            speed: speed
        )

        isSpeaking = false
        isBuffering = false
        errorMessage = nil

        if wasFinished {
            wantsPlayback = false
            isPreparing = false
            isPaused = false
            isFinished = true
            let last = max(plan.chunks.count - 1, 0)
            currentChunkIndex = last
            currentPositionInChunk = 0
            rebuildTimeline()
            currentPositionInChunk = chunkDuration(for: last)
            currentTime = totalDuration
            progress = totalDuration > 0 ? 1 : 0
            updateTimeline(at: totalDuration)
            updateNowPlaying()
            return
        }

        if let resume, let target = chunkIndex(forSentenceID: resume.sentenceID) {
            pendingResume = resume
            currentChunkIndex = target
            currentPositionInChunk = 0
            rebuildTimeline()
            if let sentence = timeline?.sentences.first(where: { $0.id == resume.sentenceID }) {
                let start = timeline?.chunkStart(at: target) ?? 0
                let sentenceDuration = max(0.001, sentence.end - sentence.start)
                let targetTime = sentence.start + sentenceDuration * resume.fraction
                currentPositionInChunk = min(
                    max(targetTime - start, 0),
                    max(chunkDuration(for: target), 0)
                )
                refreshCurrentTimeFromChunk()
                updateTimeline(at: currentTime)
            }
        } else {
            let target = min(max(currentChunkIndex, 0), plan.chunks.count - 1)
            currentChunkIndex = target
            rebuildTimeline()
        }

        wantsPlayback = wasPlaying
        isPaused = wasPaused && !wasPlaying
        isFinished = false
        isPreparing = true
        if isSessionActive {
            releaseDuckingWhilePaused()
        }
        rebuildRenderQueue(prioritizing: currentChunkIndex)
        ensureRendering()
        updateNowPlaying()
    }

    func clearError() {
        errorMessage = nil
    }

    // MARK: - Rendering

    private func chunkDuration(for index: Int) -> TimeInterval {
        if let rendered = renderedChunks[index] {
            return rendered.duration
        }
        if chunkEstimates.indices.contains(index) {
            return chunkEstimates[index]
        }
        return 0
    }

    private func rebuildTimeline() {
        guard let plan, let script, !plan.chunks.isEmpty else {
            timeline = nil
            totalDuration = 0
            progress = 0
            return
        }
        capturePositionFromPlayer()
        let durations = plan.chunks.indices.map { chunkDuration(for: $0) }
        let next = NarrationTimeline.build(
            script: script,
            chunks: plan.chunks,
            chunkDurations: durations
        )
        timeline = next
        totalDuration = next.duration
        currentChunkIndex = min(max(currentChunkIndex, 0), plan.chunks.count - 1)
        currentPositionInChunk = min(
            max(currentPositionInChunk, 0),
            max(chunkDuration(for: currentChunkIndex), 0)
        )
        if let previewTime {
            // A lookahead chunk finishing during a drag must not move the
            // visible position back to the paused audio.
            currentTime = NarrationTimeline.clampedScrubTime(previewTime, duration: totalDuration)
        } else {
            currentTime = min(
                max(next.chunkStart(at: currentChunkIndex) + currentPositionInChunk, 0),
                totalDuration
            )
        }
        progress = totalDuration > 0 ? min(max(currentTime / totalDuration, 0), 1) : 0
        updateTimeline(at: currentTime)
    }

    private func refreshCurrentTimeFromChunk() {
        if let previewTime {
            currentTime = NarrationTimeline.clampedScrubTime(previewTime, duration: totalDuration)
        } else {
            let start = timeline?.chunkStart(at: currentChunkIndex) ?? 0
            currentTime = min(max(start + currentPositionInChunk, 0), totalDuration)
        }
        progress = totalDuration > 0 ? min(max(currentTime / totalDuration, 0), 1) : 0
    }

    private func capturePositionFromPlayer() {
        guard let audioPlayer, playerChunkIndex == currentChunkIndex else { return }
        currentPositionInChunk = min(max(audioPlayer.currentTime, 0), max(audioPlayer.duration, 0))
    }

    private func rebuildRenderQueue(prioritizing index: Int?) {
        guard let plan else {
            renderQueue = []
            return
        }
        let pending = plan.chunks.indices.filter {
            renderedChunks[$0] == nil && !failedChunks.contains($0)
        }
        // Keep a bounded forward window. Rendering the whole article ahead of
        // the listener wastes CPU/tmp; seeking back simply renders on demand.
        let anchor = max(0, min(index ?? currentChunkIndex, plan.chunks.count - 1))
        let upper = min(plan.chunks.count - 1, anchor + renderLookahead)
        renderQueue = pending.filter { $0 >= anchor && $0 <= upper }
    }

    private func ensureRendering() {
        guard renderTask == nil, !renderQueue.isEmpty else { return }
        let epoch = renderEpoch
        renderTask = Task { [weak self] in
            guard let self else { return }
            await self.renderQueuedChunks(epoch: epoch)
        }
    }

    /// Start a fresh sequential render pass. The old in-flight chunk is
    /// discarded because the epoch changed, which is how stale audio from a
    /// previous voice/speed/pitch or a previous seek target is thrown away.
    private func restartRendering(prioritizing index: Int?) {
        renderTask?.cancel()
        renderTask = nil
        renderingChunkIndex = nil
        renderEpoch += 1
        rebuildRenderQueue(prioritizing: index)
        ensureRendering()
    }

    /// Ask for one chunk while preserving an in-flight render that is already
    /// producing it (or that will produce it next).
    private func requestRender(of index: Int) {
        guard let plan, plan.chunks.indices.contains(index), renderedChunks[index] == nil else {
            return
        }
        if failedChunks.contains(index) {
            failedChunks.remove(index)
            errorMessage = nil
        }
        if renderTask != nil {
            if renderingChunkIndex == index { return }
            if renderQueue.first == index { return }
        }
        restartRendering(prioritizing: index)
    }

    private func nextQueuedChunk() -> Int? {
        while let index = renderQueue.first {
            renderQueue.removeFirst()
            if renderedChunks[index] != nil || failedChunks.contains(index) {
                continue
            }
            return index
        }
        return nil
    }

    private func renderQueuedChunks(epoch: Int) async {
        defer {
            if epoch == renderEpoch {
                renderingChunkIndex = nil
                renderTask = nil
            }
        }
        while !Task.isCancelled, epoch == renderEpoch {
            // A paused player keeps its current buffered chunk, but must not
            // keep synthesizing the lookahead in the background.
            if isRenderSuspended, renderQueue.first != currentChunkIndex { break }
            guard let index = nextQueuedChunk() else { break }
            renderingChunkIndex = index
            guard chunks.indices.contains(index) else { continue }
            let chunk = chunks[index]
            let voice = activeVoiceIdentifier
            let speed = activeSpeed
            let pitch = activePitch
            do {
                let rendered = try await NarrationAudioRenderer.render(
                    text: chunk.text,
                    voiceIdentifier: voice,
                    speed: speed,
                    pitch: pitch
                )
                guard !Task.isCancelled, epoch == renderEpoch else {
                    try? FileManager.default.removeItem(at: rendered.fileURL)
                    return
                }
                renderingChunkIndex = nil
                renderedChunks[index] = RenderedChunk(
                    fileURL: rendered.fileURL,
                    duration: rendered.duration
                )
                if chunkEstimates.indices.contains(index) {
                    // Keep the real duration even after the file is evicted so
                    // the global timeline does not jump backward to an estimate.
                    chunkEstimates[index] = rendered.duration
                }
                trimRenderedChunks(around: currentChunkIndex)
                chunkDidRender(index)
            } catch is CancellationError {
                if epoch == renderEpoch {
                    renderingChunkIndex = nil
                }
                return
            } catch {
                guard epoch == renderEpoch else { return }
                renderingChunkIndex = nil
                chunkDidFail(index)
                return
            }
        }
    }

    private func trimRenderedChunks(around index: Int) {
        let lower = max(0, index - 1)
        let upper = min(max(chunks.count - 1, 0), index + renderLookahead)
        let evicted = renderedChunks.keys.filter { $0 < lower || $0 > upper }
        for key in evicted {
            if let rendered = renderedChunks.removeValue(forKey: key) {
                try? FileManager.default.removeItem(at: rendered.fileURL)
            }
        }
    }

    private func chunkDidRender(_ index: Int) {
        rebuildTimeline()
        guard index == currentChunkIndex else {
            updateNowPlaying()
            return
        }

        isPreparing = false
        isBuffering = false
        applyPendingResumeIfNeeded()
        refreshCurrentTimeFromChunk()
        updateTimeline(at: currentTime)

        if installCurrentPlayerIfNeeded() {
            if wantsPlayback {
                _ = startCurrentPlayer()
            } else {
                isSpeaking = false
                isPaused = true
                updateNowPlaying()
            }
        } else {
            isSpeaking = false
            isPaused = true
            updateNowPlaying()
        }
    }

    private func chunkDidFail(_ index: Int) {
        failedChunks.insert(index)
        if index == currentChunkIndex {
            isPreparing = false
            isBuffering = false
            isSpeaking = false
            isPaused = true
            isFinished = false
            wantsPlayback = false
            errorMessage = "Narration could not be prepared. Try again."
            if isSessionActive {
                releaseDuckingWhilePaused()
            }
        } else {
            // The current chunk keeps playing; only the background synthesis
            // for this article stops until the next request retries it.
            errorMessage = "Narration could not be prepared. Try again."
        }
        updateNowPlaying()
    }

    private func applyPendingResumeIfNeeded() {
        guard let resume = pendingResume else { return }
        pendingResume = nil
        guard let timeline,
              let sentence = timeline.sentences.first(where: { $0.id == resume.sentenceID }) else {
            return
        }
        let start = timeline.chunkStart(at: currentChunkIndex)
        let duration = max(0.001, sentence.end - sentence.start)
        let target = sentence.start + duration * resume.fraction
        currentPositionInChunk = min(
            max(target - start, 0),
            max(chunkDuration(for: currentChunkIndex), 0)
        )
    }

    private func installCurrentPlayerIfNeeded() -> Bool {
        if let audioPlayer, playerChunkIndex == currentChunkIndex {
            return true
        }
        guard makePlayer(forChunk: currentChunkIndex) != nil else {
            return false
        }
        return true
    }

    private func makePlayer(forChunk index: Int) -> AVAudioPlayer? {
        guard let rendered = renderedChunks[index] else { return nil }
        do {
            let player = try AVAudioPlayer(contentsOf: rendered.fileURL)
            player.delegate = self
            player.prepareToPlay()
            audioPlayer?.delegate = nil
            audioPlayer?.stop()
            audioPlayer = player
            playerChunkIndex = index
            player.currentTime = min(
                max(currentPositionInChunk, 0),
                max(player.duration, 0)
            )
            return player
        } catch {
            errorMessage = "Narration audio could not be decoded."
            return nil
        }
    }

    @discardableResult
    private func startCurrentPlayer() -> Bool {
        guard installCurrentPlayerIfNeeded(), let player = audioPlayer else {
            isSpeaking = false
            isPaused = true
            return false
        }
        guard activateSession() else {
            wantsPlayback = false
            isSpeaking = false
            isPaused = true
            return false
        }
        guard player.play() else {
            errorMessage = "Narration could not start audio playback."
            isSpeaking = false
            isPaused = true
            wantsPlayback = false
            return false
        }
        isSpeaking = true
        isPaused = false
        isFinished = false
        isBuffering = false
        ensureProgressTicker()
        updateNowPlaying()
        return true
    }

    private func deleteRenderedChunks() {
        for rendered in renderedChunks.values {
            try? FileManager.default.removeItem(at: rendered.fileURL)
        }
        renderedChunks.removeAll()
    }

    private func stopCurrentPlayer() {
        audioPlayer?.delegate = nil
        audioPlayer?.stop()
        audioPlayer = nil
        playerChunkIndex = nil
    }

    // MARK: - Playback state

    private var isAtEnd: Bool {
        guard !chunks.isEmpty, totalDuration > 0 else { return false }
        guard currentChunkIndex == chunks.count - 1 else { return false }
        let duration = chunkDuration(for: currentChunkIndex)
        return currentPositionInChunk >= max(0, duration - 0.05)
    }

    private func resetToStart() {
        stopCurrentPlayer()
        previewTime = nil
        isSpeaking = false
        isBuffering = false
        isFinished = false
        isPaused = false
        isPreparing = false
        currentChunkIndex = 0
        currentPositionInChunk = 0
        pendingResume = nil
        currentTime = 0
        progress = 0
        updateTimeline(at: 0)
    }

    private func seekToSentence(_ sentence: NarrationSentence) {
        guard let timeline, let target = timeline.sentences.first(where: { $0.id == sentence.id }) else {
            return
        }
        seek(seconds: target.start)
    }

    private func seek(toChunk index: Int, offset: TimeInterval, play: Bool? = nil) {
        guard let plan, plan.chunks.indices.contains(index) else { return }
        previewTime = nil
        if let play {
            wantsPlayback = play
        }
        pendingResume = nil
        currentChunkIndex = index
        currentPositionInChunk = min(max(offset, 0), max(chunkDuration(for: index), 0))

        if isPreparing {
            trimRenderedChunks(around: index)
            rebuildTimeline()
            isPaused = !wantsPlayback
            requestRender(of: index)
            updateNowPlaying()
            return
        }

        stopCurrentPlayer()
        isSpeaking = false
        isFinished = false
        isBuffering = false
        isPaused = false

        trimRenderedChunks(around: index)
        rebuildTimeline()

        if renderedChunks[index] != nil {
            _ = installCurrentPlayerIfNeeded()
            if wantsPlayback {
                _ = startCurrentPlayer()
                rebuildRenderQueue(prioritizing: index)
                ensureRendering()
            } else {
                isPaused = true
            }
            updateNowPlaying()
            return
        }

        if failedChunks.contains(index) {
            failedChunks.remove(index)
            errorMessage = nil
        }
        isBuffering = true
        isPaused = !wantsPlayback
        if isSessionActive {
            releaseDuckingWhilePaused()
        }
        requestRender(of: index)
        updateNowPlaying()
    }

    private func chunkIndex(forSentenceID id: Int) -> Int? {
        guard let plan else { return nil }
        return plan.chunks.firstIndex { $0.sentenceIDs.contains(id) }
    }

    private func currentResume() -> PendingResume? {
        guard let timeline, let currentSentenceID,
              let sentence = timeline.sentences.first(where: { $0.id == currentSentenceID }) else {
            return nil
        }
        let duration = max(0.001, sentence.end - sentence.start)
        let fraction = min(max((currentTime - sentence.start) / duration, 0), 1)
        return PendingResume(sentenceID: currentSentenceID, fraction: fraction)
    }

    private func finishPlayback() {
        audioPlayer?.stop()
        previewTime = nil
        if let last = chunks.indices.last {
            currentChunkIndex = last
            currentPositionInChunk = chunkDuration(for: last)
        }
        isSpeaking = false
        isPaused = false
        isFinished = true
        isBuffering = false
        isPreparing = false
        isRenderSuspended = true
        wantsPlayback = false
        currentWordRange = nil
        currentWordText = nil
        currentTime = totalDuration
        progress = totalDuration > 0 ? 1 : 0
        updateTimeline(at: currentTime)
        updateNowPlaying()
        deactivateSession()
    }

    private func haltPlayback() {
        renderTask?.cancel()
        renderTask = nil
        renderingChunkIndex = nil
        renderEpoch += 1
        stopCurrentPlayer()
        deleteRenderedChunks()
        failedChunks.removeAll()
        chunkEstimates.removeAll()
        renderQueue.removeAll()
        plan = nil
        chunks = []
        chapters = []
        readTimeMinutes = nil
        timeline = nil
        pendingResume = nil
        previewTime = nil
        wantsPlayback = false
        isPreparing = false
        isSpeaking = false
        isPaused = false
        isFinished = false
        isBuffering = false
        isRenderSuspended = false
        currentChunkIndex = 0
        currentPositionInChunk = 0
        currentSentenceID = nil
        currentParagraphID = nil
        currentWordRange = nil
        currentWordText = nil
        currentTime = 0
        totalDuration = 0
        progress = 0
        resumeAfterInterruption = false
        activeVoiceIdentifier = nil
        activeSpeed = 1
        activePitch = 1
        errorMessage = nil
        deactivateSession()
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    private func updateTimeline(at time: TimeInterval) {
        guard let timeline, !timeline.isEmpty else {
            currentSentenceID = nil
            currentParagraphID = nil
            currentWordRange = nil
            currentWordText = nil
            return
        }
        guard let sentence = timeline.sentence(at: time) else { return }
        currentSentenceID = sentence.id
        currentParagraphID = sentence.paragraphIndex
        if let word = timeline.word(at: time, in: sentence) {
            currentWordRange = word.range
            currentWordText = word.text
        } else {
            currentWordRange = nil
            currentWordText = nil
        }
    }

    private func refreshFromPlayer() {
        // Only sample the player that is actually speaking. Sampling a paused
        // or finished player would overwrite the position the user just left,
        // and a drag preview owns the visible position until it is committed.
        guard isSpeaking, previewTime == nil,
              let audioPlayer, playerChunkIndex == currentChunkIndex else { return }
        currentPositionInChunk = min(max(audioPlayer.currentTime, 0), max(audioPlayer.duration, 0))
        refreshCurrentTimeFromChunk()
        updateTimeline(at: currentTime)
    }

    /// One long-lived sampler instead of a task that every chunk transition had
    /// to start again. A missed start used to leave the duration bar frozen
    /// while audio kept playing; keeping the ticker alive removes that failure
    /// mode. It samples at 10 Hz only while a player is speaking and idles at
    /// 4 Hz otherwise.
    private func ensureProgressTicker() {
        guard progressTask == nil else { return }
        progressTask = Task { [weak self] in
            while !Task.isCancelled {
                let interval = (self?.isSpeaking ?? false) ? 100 : 250
                try? await Task.sleep(for: .milliseconds(interval))
                guard let self, !Task.isCancelled else { break }
                self.refreshFromPlayer()
            }
        }
    }

    // MARK: - Audio session

    private func activateSession() -> Bool {
        guard AppAudioSessionCoordinator.narrationDidStart() else {
            if !isSessionActive {
                // Do not leave a failed first activation owning the shared
                // session; the next attempt must be free to configure it.
                AppAudioSessionCoordinator.narrationDidStop()
            }
            errorMessage = "Narration could not start audio playback."
            return false
        }
        isSessionActive = true
        return true
    }

    /// Releases narration's claim on the shared session. Reading noise is an
    /// independent owner, so the coordinator keeps the session alive for it
    /// instead of cutting the noise off when narration ends.
    private func deactivateSession() {
        AppAudioSessionCoordinator.narrationDidStop()
        isSessionActive = false
    }

    /// A real pause releases Apple Music ducking. A buffering gap toward an
    /// intended play keeps ducking so the music does not swell between chunks.
    private func releaseDuckingWhilePaused() {
        guard isSessionActive, !wantsPlayback else { return }
        AppAudioSessionCoordinator.narrationDidPause()
    }

    private func observeInterruptions() {
        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let info = notification.userInfo,
                  let typeRaw = info[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: typeRaw) else {
                return
            }
            let optionsRaw = info[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
            Task { @MainActor [weak self] in
                self?.handleInterruption(type: type, optionsRaw: optionsRaw)
            }
        }
    }

    private func handleInterruption(type: AVAudioSession.InterruptionType, optionsRaw: UInt) {
        switch type {
        case .began:
            resumeAfterInterruption = wantsPlayback || isSpeaking
            if isSpeaking || wantsPlayback {
                pause()
            }
        case .ended:
            let options = AVAudioSession.InterruptionOptions(rawValue: optionsRaw)
            let shouldResume = resumeAfterInterruption
            resumeAfterInterruption = false
            if options.contains(.shouldResume), shouldResume, isPaused {
                play()
            }
        @unknown default:
            break
        }
    }

    // MARK: - Now Playing

    private func setupRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()

        remoteTokens.append(center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.play() }
            return .success
        })
        remoteTokens.append(center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.pause() }
            return .success
        })
        remoteTokens.append(center.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.toggle() }
            return .success
        })
        remoteTokens.append(center.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.nextSentence() }
            return .success
        })
        remoteTokens.append(center.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.previousSentence() }
            return .success
        })
        remoteTokens.append(center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let event = event as? MPChangePlaybackPositionCommandEvent else {
                return .commandFailed
            }
            let position = event.positionTime
            Task { @MainActor in self?.seek(seconds: position) }
            return .success
        })

        center.playCommand.isEnabled = true
        center.pauseCommand.isEnabled = true
        center.togglePlayPauseCommand.isEnabled = true
        center.nextTrackCommand.isEnabled = true
        center.previousTrackCommand.isEnabled = true
        center.changePlaybackPositionCommand.isEnabled = true
    }

    private func updateNowPlaying() {
        guard let script, !script.sentences.isEmpty, !title.isEmpty,
              audioPlayer != nil || isSpeaking || isPaused || isBuffering || isFinished || isPreparing else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }

        let duration = max(totalDuration, 0)
        let elapsed = isFinished
            ? duration
            : min(max(currentTime, 0), duration)
        // Buffering toward a play intent is still a playing transport: the
        // lock screen must not show a paused state while the first chunk renders.
        let rate: Double = (isSpeaking || (isBuffering && wantsPlayback)) ? 1 : 0

        var info: [String: Any] = [
            MPMediaItemPropertyTitle: title,
            MPMediaItemPropertyArtist: author.isEmpty ? "Posterior" : author,
            MPMediaItemPropertyAlbumTitle: "Posterior",
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: elapsed,
            MPNowPlayingInfoPropertyPlaybackRate: rate,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: 1.0,
            MPNowPlayingInfoPropertyIsLiveStream: false,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
        ]
        if let documentID {
            info[MPNowPlayingInfoPropertyExternalContentIdentifier] = documentID
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    // MARK: - AVAudioPlayerDelegate

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        let playerID = ObjectIdentifier(player)
        Task { @MainActor [weak self] in
            guard let self, let current = self.audioPlayer,
                  ObjectIdentifier(current) == playerID,
                  self.playerChunkIndex == self.currentChunkIndex else { return }
            if flag {
                self.advanceAfterChunk()
            } else {
                self.failCurrentPlaybackChunk()
            }
        }
    }

    nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        let playerID = ObjectIdentifier(player)
        Task { @MainActor [weak self] in
            guard let self, let current = self.audioPlayer,
                  ObjectIdentifier(current) == playerID,
                  self.playerChunkIndex == self.currentChunkIndex else { return }
            self.failCurrentPlaybackChunk()
        }
    }

    /// A player/decode failure is not a completed article. Drop the bad audio
    /// file, keep the current position, and leave the chunk retryable through
    /// the normal Play/seek path instead of showing elapsed == duration.
    private func failCurrentPlaybackChunk() {
        let index = currentChunkIndex
        if isSpeaking, let player = audioPlayer {
            currentPositionInChunk = min(
                max(player.currentTime, 0),
                max(chunkDuration(for: index), 0)
            )
        }
        audioPlayer?.delegate = nil
        audioPlayer?.stop()
        audioPlayer = nil
        playerChunkIndex = nil
        previewTime = nil
        if let rendered = renderedChunks.removeValue(forKey: index) {
            try? FileManager.default.removeItem(at: rendered.fileURL)
        }
        failedChunks.insert(index)
        isSpeaking = false
        isPaused = true
        isFinished = false
        isBuffering = false
        isPreparing = false
        wantsPlayback = false
        errorMessage = "Narration audio could not be played. Try again."
        rebuildTimeline()
        refreshCurrentTimeFromChunk()
        updateTimeline(at: currentTime)
        if isSessionActive {
            releaseDuckingWhilePaused()
        }
        updateNowPlaying()
    }

    private func advanceAfterChunk() {
        guard let plan else {
            finishPlayback()
            return
        }
        let next = currentChunkIndex + 1
        guard next < plan.chunks.count else {
            finishPlayback()
            return
        }

        audioPlayer?.delegate = nil
        audioPlayer?.stop()
        audioPlayer = nil
        playerChunkIndex = nil
        previewTime = nil
        isSpeaking = false
        pendingResume = nil
        currentChunkIndex = next
        currentPositionInChunk = 0
        trimRenderedChunks(around: next)
        rebuildTimeline()
        refreshCurrentTimeFromChunk()
        updateTimeline(at: currentTime)

        if renderedChunks[next] != nil {
            isBuffering = false
            if wantsPlayback {
                if !startCurrentPlayer() {
                    updateNowPlaying()
                }
                rebuildRenderQueue(prioritizing: next)
                ensureRendering()
            } else {
                isPaused = true
                updateNowPlaying()
            }
            return
        }

        isBuffering = true
        isPaused = !wantsPlayback
        if failedChunks.contains(next) {
            failedChunks.remove(next)
            errorMessage = nil
        }
        if isSessionActive {
            releaseDuckingWhilePaused()
        }
        requestRender(of: next)
        updateNowPlaying()
    }
}
