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

@MainActor
@Observable
final class NarrationController: NSObject, AVAudioPlayerDelegate {
    var title = ""
    var author = ""
    var documentID: String?
    var forum: Forum = .lessWrong
    var script: NarrationScript?
    var mode: ListeningMode = .follow

    var isPreparing = false
    var isSpeaking = false
    var isPaused = false
    var isFinished = false
    var currentSentenceID: Int?
    var currentParagraphID: Int?
    var currentWordRange: NSRange?
    var currentWordText: String?
    var progress: Double = 0
    var currentTime: TimeInterval = 0
    var totalDuration: TimeInterval = 0
    var errorMessage: String?

    @ObservationIgnored private let settings: SettingsStore
    @ObservationIgnored private var audioPlayer: AVAudioPlayer?
    @ObservationIgnored private var audioURL: URL?
    @ObservationIgnored private var timeline: NarrationTimeline?
    @ObservationIgnored private var renderTask: Task<Void, Never>?
    @ObservationIgnored private var progressTask: Task<Void, Never>?
    @ObservationIgnored private var interruptionObserver: NSObjectProtocol?
    @ObservationIgnored private var remoteTokens: [Any] = []
    @ObservationIgnored private var resumeAfterInterruption = false
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var shouldPlayWhenReady = false
    @ObservationIgnored private var pendingPaused = false
    @ObservationIgnored private var pendingFinished = false
    @ObservationIgnored private var pendingResume: PendingResume?
    @ObservationIgnored private var renderedVoiceIdentifier: String?
    @ObservationIgnored private var renderedSpeed: Double?
    @ObservationIgnored private var renderedPitch: Double?
    @ObservationIgnored private var renderingVoiceIdentifier: String?
    @ObservationIgnored private var renderingSpeed: Double?
    @ObservationIgnored private var renderingPitch: Double?

    private struct PendingResume {
        let sentenceID: Int
        let fraction: Double
    }

    init(settings: SettingsStore) {
        self.settings = settings
        super.init()
        setupRemoteCommands()
        observeInterruptions()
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
        audioPlayer != nil && timeline != nil && !isPreparing
    }

    var isActive: Bool {
        script != nil && (isPreparing || isSpeaking || isPaused)
    }

    var nextSentenceText: String? {
        guard let script, let currentSentenceID else { return nil }
        return script.nextSentence(after: currentSentenceID)?.text
    }

    func open(document: ReaderDocument, startPlaying: Bool) {
        if documentID == document.id, script != nil {
            if isPreparing {
                shouldPlayWhenReady = shouldPlayWhenReady || startPlaying
                return
            }
            if audioPlayer != nil {
                if startPlaying, !isSpeaking {
                    play()
                }
                return
            }
        }

        haltPlayback()
        title = document.title
        author = document.author
        documentID = document.id
        forum = document.forum

        var parts = [document.title]
        if !document.author.isEmpty {
            parts.append("By \(document.author)")
        }
        if !document.plainText.isEmpty {
            parts.append(document.plainText)
        }
        let nextScript = NarrationScript.segment(parts.joined(separator: "\n\n"))
        guard !nextScript.sentences.isEmpty else {
            script = nil
            errorMessage = "This article has no text to read aloud."
            return
        }

        script = nextScript
        currentSentenceID = nextScript.sentences.first?.id
        currentParagraphID = nextScript.sentences.first?.paragraphIndex
        currentWordRange = nil
        currentWordText = nil
        progress = 0
        currentTime = 0
        totalDuration = 0
        isFinished = false
        isPaused = false
        isSpeaking = false
        errorMessage = nil
        pendingResume = nil
        pendingPaused = !startPlaying
        pendingFinished = false
        shouldPlayWhenReady = startPlaying
        startRender(voice: settings.speechVoiceIdentifier, speed: settings.speechSpeed, pitch: settings.speechPitch, text: scriptText(nextScript))
    }

    func play() {
        guard let audioPlayer else {
            if isPreparing {
                shouldPlayWhenReady = true
            } else {
                errorMessage = "Narration is not ready yet."
            }
            return
        }
        guard !isPreparing else { return }
        if isSpeaking { return }

        if isFinished || audioPlayer.currentTime >= max(0, audioPlayer.duration - 0.05) {
            audioPlayer.currentTime = 0
            isFinished = false
            currentTime = 0
            progress = 0
            updateTimeline(at: 0)
        }

        guard activateSession() else { return }
        guard audioPlayer.play() else {
            errorMessage = "Narration could not start audio playback."
            return
        }
        isSpeaking = true
        isPaused = false
        isFinished = false
        startProgressTask()
        updateNowPlaying()
    }

    func pause() {
        guard isSpeaking, let audioPlayer else { return }
        audioPlayer.pause()
        isSpeaking = false
        isPaused = true
        stopProgressTask()
        releaseDuckingWhilePaused()
        refreshFromPlayer()
        updateNowPlaying()
    }

    func toggle() {
        if isSpeaking {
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
        guard let audioPlayer, totalDuration > 0 else { return }
        let target = min(max(seconds, 0), totalDuration)
        if target >= totalDuration - 0.05 {
            audioPlayer.currentTime = totalDuration
            updateTimeline(at: totalDuration)
            finishPlayback()
            return
        }
        audioPlayer.currentTime = target
        isFinished = false
        currentTime = target
        progress = totalDuration > 0 ? target / totalDuration : 0
        updateTimeline(at: target)
        updateNowPlaying()
    }

    /// Updates the visible sentence and word while the scrubber is dragged,
    /// without moving the audio until the drag ends.
    func preview(at seconds: TimeInterval) {
        guard totalDuration > 0 else { return }
        let target = min(max(seconds, 0), totalDuration)
        currentTime = target
        progress = target / totalDuration
        updateTimeline(at: target)
    }

    func reconfigureIfNeeded() {
        guard let script else { return }
        let voice = settings.speechVoiceIdentifier
        let speed = settings.speechSpeed
        let pitch = settings.speechPitch

        if isPreparing {
            guard renderingVoiceIdentifier != voice
                || renderingSpeed != speed
                || renderingPitch != pitch else { return }
            shouldPlayWhenReady = shouldPlayWhenReady || isSpeaking
            startRender(voice: voice, speed: speed, pitch: pitch, text: scriptText(script))
            return
        }

        guard audioPlayer != nil else {
            if !isPreparing {
                pendingPaused = false
                pendingFinished = false
                shouldPlayWhenReady = false
                startRender(voice: voice, speed: speed, pitch: pitch, text: scriptText(script))
            }
            return
        }

        guard renderedVoiceIdentifier != voice
            || renderedSpeed != speed
            || renderedPitch != pitch else { return }

        let wasPlaying = isSpeaking
        let wasPaused = isPaused
        let wasFinished = isFinished
        let resume = currentResume()
        stopCurrentAudio(keepScript: true)
        pendingResume = resume
        pendingPaused = wasPaused
        pendingFinished = wasFinished
        shouldPlayWhenReady = wasPlaying
        startRender(voice: voice, speed: speed, pitch: pitch, text: scriptText(script))
    }

    func clearError() {
        errorMessage = nil
    }

    // MARK: - Rendering

    private func scriptText(_ script: NarrationScript) -> String {
        script.paragraphs.map(\.text).joined(separator: "\n\n")
    }

    private func startRender(voice: String?, speed: Double, pitch: Double, text: String) {
        renderTask?.cancel()
        renderTask = nil
        generation += 1
        let requestID = generation
        isPreparing = true
        errorMessage = nil
        renderingVoiceIdentifier = voice
        renderingSpeed = speed
        renderingPitch = pitch
        renderedVoiceIdentifier = nil
        renderedSpeed = nil
        renderedPitch = nil

        renderTask = Task { [weak self] in
            do {
                let rendered = try await NarrationAudioRenderer.render(
                    text: text,
                    voiceIdentifier: voice,
                    speed: speed,
                    pitch: pitch
                )
                guard let self, !Task.isCancelled, requestID == self.generation else {
                    try? FileManager.default.removeItem(at: rendered.fileURL)
                    return
                }
                self.install(
                    rendered,
                    voice: voice,
                    speed: speed,
                    pitch: pitch
                )
            } catch is CancellationError {
                return
            } catch {
                guard let self, requestID == self.generation else { return }
                self.failRender()
            }
        }
    }

    private func install(
        _ rendered: RenderedNarration,
        voice: String?,
        speed: Double,
        pitch: Double
    ) {
        do {
            let player = try AVAudioPlayer(contentsOf: rendered.fileURL)
            player.delegate = self
            player.prepareToPlay()

            if let old = audioURL, old != rendered.fileURL {
                try? FileManager.default.removeItem(at: old)
            }
            audioPlayer?.delegate = nil
            audioPlayer?.stop()
            audioPlayer = player
            audioURL = rendered.fileURL
            renderedVoiceIdentifier = voice
            renderedSpeed = speed
            renderedPitch = pitch
            renderingVoiceIdentifier = nil
            renderingSpeed = nil
            renderingPitch = nil
            isPreparing = false
            isSpeaking = false
            isPaused = pendingPaused
            isFinished = pendingFinished
            let shouldPlay = shouldPlayWhenReady
            shouldPlayWhenReady = false
            pendingPaused = false
            pendingFinished = false
            totalDuration = player.duration
            timeline = script.map {
                NarrationTimeline.build(script: $0, duration: player.duration)
            }
            currentTime = 0
            progress = 0
            applyResumeIfNeeded()
            if shouldPlay {
                play()
            } else {
                if isFinished {
                    currentTime = totalDuration
                    progress = 1
                    currentWordRange = nil
                    currentWordText = nil
                }
                updateNowPlaying()
            }
        } catch {
            try? FileManager.default.removeItem(at: rendered.fileURL)
            failRender()
        }
    }

    private func failRender() {
        isPreparing = false
        isSpeaking = false
        isPaused = false
        renderingVoiceIdentifier = nil
        renderingSpeed = nil
        renderingPitch = nil
        shouldPlayWhenReady = false
        pendingPaused = false
        pendingFinished = false
        errorMessage = "Narration could not be prepared. Try again."
        updateNowPlaying()
    }

    // MARK: - Playback state

    private func seekToSentence(_ sentence: NarrationSentence) {
        guard let timeline, let target = timeline.sentences.first(where: { $0.id == sentence.id }) else {
            return
        }
        seek(seconds: target.start)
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

    private func applyResumeIfNeeded() {
        guard let resume = pendingResume,
              let timeline,
              let sentence = timeline.sentences.first(where: { $0.id == resume.sentenceID }) else {
            pendingResume = nil
            updateTimeline(at: 0)
            return
        }
        pendingResume = nil
        let time = sentence.start + (sentence.end - sentence.start) * resume.fraction
        audioPlayer?.currentTime = time
        currentTime = time
        progress = totalDuration > 0 ? time / totalDuration : 0
        updateTimeline(at: time)
    }

    private func stopCurrentAudio(keepScript: Bool) {
        audioPlayer?.delegate = nil
        audioPlayer?.stop()
        audioPlayer = nil
        stopProgressTask()
        if let audioURL {
            try? FileManager.default.removeItem(at: audioURL)
            self.audioURL = nil
        }
        timeline = nil
        isSpeaking = false
        isPaused = false
        isFinished = false
        isPreparing = true
        currentTime = 0
        progress = 0
        totalDuration = 0
        renderedVoiceIdentifier = nil
        renderedSpeed = nil
        renderedPitch = nil
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        if !keepScript {
            script = nil
        }
    }

    private func haltPlayback() {
        renderTask?.cancel()
        renderTask = nil
        generation += 1
        stopCurrentAudio(keepScript: true)
        progressTask?.cancel()
        progressTask = nil
        isPreparing = false
        shouldPlayWhenReady = false
        pendingPaused = false
        pendingFinished = false
        pendingResume = nil
        resumeAfterInterruption = false
        renderingVoiceIdentifier = nil
        renderingSpeed = nil
        renderingPitch = nil
        currentSentenceID = nil
        currentParagraphID = nil
        currentWordRange = nil
        currentWordText = nil
        deactivateSession()
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    private func finishPlayback() {
        audioPlayer?.stop()
        isSpeaking = false
        isPaused = false
        isFinished = true
        currentWordRange = nil
        currentWordText = nil
        stopProgressTask()
        currentTime = totalDuration
        progress = 1
        updateNowPlaying()
        deactivateSession()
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
        guard let audioPlayer else { return }
        let time = min(max(audioPlayer.currentTime, 0), max(audioPlayer.duration, 0))
        currentTime = time
        progress = totalDuration > 0 ? min(max(time / totalDuration, 0), 1) : 0
        updateTimeline(at: time)
    }

    private func startProgressTask() {
        stopProgressTask()
        progressTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                guard let self, !Task.isCancelled else { break }
                self.refreshFromPlayer()
            }
        }
    }

    private func stopProgressTask() {
        progressTask?.cancel()
        progressTask = nil
    }

    // MARK: - Audio session

    private func activateSession() -> Bool {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
            try session.setActive(true)
            return true
        } catch {
            errorMessage = "Narration could not start audio playback."
            return false
        }
    }

    private func deactivateSession() {
        do {
            try AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        } catch {
            // The system can refuse deactivation while another route is settling;
            // playback has already stopped, so this is not a user-facing failure.
        }
    }

    private func releaseDuckingWhilePaused() {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .spokenAudio, options: [.mixWithOthers])
            try session.setActive(true)
        } catch {
            // The paused audio is still controlled by Now Playing; a failed
            // category change must not stop the user from resuming.
        }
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
            resumeAfterInterruption = isSpeaking
            if isSpeaking { pause() }
        case .ended:
            let options = AVAudioSession.InterruptionOptions(rawValue: optionsRaw)
            let shouldResume = resumeAfterInterruption
            resumeAfterInterruption = false
            if options.contains(.shouldResume), shouldResume, isPaused, audioPlayer != nil {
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
        guard let audioPlayer, script != nil, !title.isEmpty else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }

        let duration = max(totalDuration, audioPlayer.duration)
        let elapsed = isFinished
            ? duration
            : min(max(audioPlayer.currentTime, 0), max(duration, 0))
        let rate: Double = isSpeaking ? 1 : 0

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
                  ObjectIdentifier(current) == playerID else { return }
            self.finishPlayback()
        }
    }

    nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        let playerID = ObjectIdentifier(player)
        Task { @MainActor [weak self] in
            guard let self, let current = self.audioPlayer,
                  ObjectIdentifier(current) == playerID else { return }
            self.errorMessage = "Narration audio could not be decoded."
            self.finishPlayback()
        }
    }
}
