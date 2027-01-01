import AVFoundation
import Foundation
import PosteriorCore
import MediaPlayer
import Observation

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

private final class NarrationSpeechBridge: NSObject, AVSpeechSynthesizerDelegate, @unchecked Sendable {
    var onWillSpeakRange: (@Sendable (String, NSRange) -> Void)?
    var onDidFinish: (@Sendable (String) -> Void)?

    func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer,
        willSpeakRangeOfSpeechString characterRange: NSRange,
        utterance: AVSpeechUtterance
    ) {
        onWillSpeakRange?(utterance.speechString, characterRange)
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        onDidFinish?(utterance.speechString)
    }
}

@MainActor
@Observable
final class NarrationController {
    var title = ""
    var author = ""
    var documentID: String?
    var forum: Forum = .lessWrong
    var script: NarrationScript?
    var mode: ListeningMode = .follow

    var isSpeaking = false
    var isPaused = false
    var isFinished = false
    var currentSentenceID: Int?
    var currentParagraphID: Int?
    var currentWordRange: NSRange?
    var currentWordText: String?
    var progress: Double = 0
    var errorMessage: String?

    @ObservationIgnored private let settings: SettingsStore
    @ObservationIgnored private let synthesizer = AVSpeechSynthesizer()
    @ObservationIgnored private let bridge = NarrationSpeechBridge()
    @ObservationIgnored private var currentUtteranceText: String?
    @ObservationIgnored private var interruptionObserver: NSObjectProtocol?
    @ObservationIgnored private var remoteTokens: [Any] = []
    @ObservationIgnored private var resumeAfterInterruption = false

    init(settings: SettingsStore) {
        self.settings = settings
        synthesizer.delegate = bridge

        bridge.onWillSpeakRange = { [weak self] text, range in
            Task { @MainActor in
                self?.handleWillSpeak(text: text, range: range)
            }
        }
        bridge.onDidFinish = { [weak self] text in
            Task { @MainActor in
                self?.handleDidFinish(text: text)
            }
        }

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
        script != nil && !(script?.sentences.isEmpty ?? true)
    }

    var nextSentenceText: String? {
        guard let script, let currentSentenceID else { return nil }
        return script.nextSentence(after: currentSentenceID)?.text
    }

    var totalDuration: TimeInterval {
        guard let script, script.wordCount > 0 else { return 0 }
        let rate = max(0.5, min(settings.speechSpeed, 2.0))
        return max(4, Double(script.wordCount) / (175.0 * rate) * 60.0)
    }

    func open(document: ReaderDocument, startPlaying: Bool) {
        if documentID == document.id, script != nil {
            if startPlaying, !isSpeaking {
                play()
            }
            return
        }

        haltSpeech()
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
        isFinished = false
        isPaused = false
        errorMessage = nil
        updateNowPlaying()

        if startPlaying {
            play()
        }
    }

    func play() {
        guard let script, !script.sentences.isEmpty else {
            errorMessage = "There is no narration loaded."
            return
        }
        if isSpeaking { return }

        if isPaused, synthesizer.isPaused {
            guard activateSession() else { return }
            if synthesizer.continueSpeaking() {
                isPaused = false
                isSpeaking = true
                updateNowPlaying()
                return
            }
        }

        if isFinished {
            currentSentenceID = script.sentences.first?.id
            currentParagraphID = script.sentences.first?.paragraphIndex
            currentWordRange = nil
            currentWordText = nil
            progress = 0
            isFinished = false
        }

        if currentSentenceID == nil {
            currentSentenceID = script.sentences.first?.id
            currentParagraphID = script.sentences.first?.paragraphIndex
        }

        guard activateSession() else { return }
        isPaused = false
        isFinished = false
        isSpeaking = true
        speakCurrentSentence()
    }

    func pause() {
        guard isSpeaking else { return }
        let paused = synthesizer.pauseSpeaking(at: .immediate)
        guard paused else { return }
        isPaused = true
        isSpeaking = false
        deactivateSession()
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
        synthesizer.stopSpeaking(at: .immediate)
        currentUtteranceText = nil
        isSpeaking = false
        isPaused = false
        isFinished = false
        progress = 0
        currentWordRange = nil
        currentWordText = nil
        if let first = script?.sentences.first {
            currentSentenceID = first.id
            currentParagraphID = first.paragraphIndex
        } else {
            currentSentenceID = nil
            currentParagraphID = nil
        }
        deactivateSession()
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    func nextSentence() {
        guard let script, let currentSentenceID,
              let next = script.nextSentence(after: currentSentenceID) else {
            finishPlayback()
            return
        }
        jump(to: next)
    }

    func previousSentence() {
        guard let script else { return }
        let current = currentSentenceID.flatMap { script.sentence(withID: $0) }
        let target = current.flatMap { script.previousSentence(before: $0.id) }
            ?? script.sentences.first
        guard let target else { return }
        jump(to: target)
    }

    func seek(seconds: TimeInterval) {
        guard let script, totalDuration > 0, !script.sentences.isEmpty else { return }
        let fraction = min(max(seconds / totalDuration, 0), 1)
        let index = min(max(Int((fraction * Double(script.sentences.count - 1)).rounded()), 0), script.sentences.count - 1)
        jump(to: script.sentences[index])
    }

    private func jump(to sentence: NarrationSentence) {
        synthesizer.stopSpeaking(at: .immediate)
        currentUtteranceText = nil
        currentSentenceID = sentence.id
        currentParagraphID = sentence.paragraphIndex
        currentWordRange = nil
        currentWordText = nil
        isFinished = false
        isPaused = false
        isSpeaking = false

        guard activateSession() else { return }
        isSpeaking = true
        speakCurrentSentence()
    }

    private func speakCurrentSentence() {
        guard let script, let sentenceID = currentSentenceID,
              let sentence = script.sentence(withID: sentenceID) else {
            finishPlayback()
            return
        }

        currentParagraphID = sentence.paragraphIndex
        currentWordRange = nil
        currentWordText = nil
        currentUtteranceText = sentence.text

        let utterance = AVSpeechUtterance(string: sentence.text)
        utterance.voice = NarrationVoiceCatalog.resolve(identifier: settings.speechVoiceIdentifier)
        let speed = Float(max(0.5, min(settings.speechSpeed, 2.0)))
        utterance.rate = min(
            max(AVSpeechUtteranceDefaultSpeechRate * speed, AVSpeechUtteranceMinimumSpeechRate),
            AVSpeechUtteranceMaximumSpeechRate
        )
        utterance.pitchMultiplier = Float(max(0.85, min(settings.speechPitch, 1.15)))
        utterance.postUtteranceDelay = 0.08
        synthesizer.speak(utterance)
        updateProgress()
        updateNowPlaying()
    }

    private func handleWillSpeak(text: String, range: NSRange) {
        guard text == currentUtteranceText,
              let script,
              let currentSentenceID,
              let sentence = script.sentence(withID: currentSentenceID) else {
            return
        }
        let full = sentence.text as NSString
        guard range.location >= 0, range.length >= 0,
              range.location + range.length <= full.length else {
            return
        }
        currentWordRange = range
        currentWordText = full.substring(with: range)
    }

    private func handleDidFinish(text: String) {
        guard text == currentUtteranceText else { return }
        guard let script, let currentID = currentSentenceID,
              let next = script.nextSentence(after: currentID) else {
            finishPlayback()
            return
        }
        currentSentenceID = next.id
        currentParagraphID = next.paragraphIndex
        currentWordRange = nil
        currentWordText = nil
        currentUtteranceText = nil
        speakCurrentSentence()
    }

    private func finishPlayback() {
        isSpeaking = false
        isPaused = false
        isFinished = true
        progress = 1
        currentWordRange = nil
        currentWordText = nil
        currentUtteranceText = nil
        deactivateSession()
        updateNowPlaying()
    }

    private func updateProgress() {
        guard let script, !script.sentences.isEmpty, let index = currentSentenceIndex else {
            progress = 0
            return
        }
        progress = Double(index) / Double(script.sentences.count)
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
            if options.contains(.shouldResume), resumeAfterInterruption {
                resumeAfterInterruption = false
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
        guard script != nil, !title.isEmpty else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }

        let duration = totalDuration
        let elapsed = isFinished ? duration : max(0, min(duration, duration * progress))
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
        ]
        if let documentID {
            info[MPNowPlayingInfoPropertyExternalContentIdentifier] = documentID
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    func clearError() {
        errorMessage = nil
    }

    private func haltSpeech() {
        synthesizer.stopSpeaking(at: .immediate)
        currentUtteranceText = nil
        isSpeaking = false
        isPaused = false
        isFinished = false
        progress = 0
        currentSentenceID = nil
        currentParagraphID = nil
        currentWordRange = nil
        currentWordText = nil
        deactivateSession()
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }
}
