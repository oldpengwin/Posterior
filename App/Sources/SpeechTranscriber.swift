import AVFoundation
import Foundation
import Observation
import Speech

enum SpeechTranscriberPhase: Equatable, Sendable {
    case idle
    case starting
    case recording
    case paused

    var isActive: Bool { self != .idle }
}

/// Holds the speech request for the audio render thread. `append` is called
/// from AVAudioEngine's real-time tap; the request is thread-safe for concurrent
/// audio appends and is only ended after the tap has been removed on the main
/// actor.
private final class SpeechBufferSink: @unchecked Sendable {
    let request: SFSpeechAudioBufferRecognitionRequest

    init(request: SFSpeechAudioBufferRecognitionRequest) {
        self.request = request
    }

    func append(_ buffer: AVAudioPCMBuffer) {
        request.append(buffer)
    }
}

@MainActor
@Observable
final class SpeechTranscriber: NSObject {
    var phase: SpeechTranscriberPhase = .idle
    var elapsed: TimeInterval = 0
    var transcript = ""
    var errorMessage: String?

    /// Called immediately before the microphone opens (after permissions), so
    /// the owning screen can silence narration/noise without changing audio
    /// state when a permission is denied.
    @ObservationIgnored var onWillStartAudio: (@MainActor () -> Void)?

    var isActive: Bool { phase.isActive }

    @ObservationIgnored private let recognizer: SFSpeechRecognizer?
    /// A segment always uses a brand-new engine, created only after the
    /// recording session is active. An engine's input node caches the first
    /// format it saw; reusing one across a playback-to-record rate change can
    /// hand `installTap` a stale format and abort the process.
    @ObservationIgnored private var audioEngine: AVAudioEngine?
    @ObservationIgnored private var sessionActivatedBySpeech = false
    @ObservationIgnored private var recognitionTask: SFSpeechRecognitionTask?
    @ObservationIgnored private var bufferSink: SpeechBufferSink?
    @ObservationIgnored private var hasInstalledTap = false
    @ObservationIgnored private var timerTask: Task<Void, Never>?
    @ObservationIgnored private var segmentStart = Date()
    @ObservationIgnored private var elapsedBeforeSegment: TimeInterval = 0
    @ObservationIgnored private var acceptedText = ""
    @ObservationIgnored private var partialText = ""
    @ObservationIgnored private var startGeneration = 0
    @ObservationIgnored private var recognitionGeneration = 0

    /// Bounded wait for the hardware input rate to settle after the session
    /// switch. In normal use the first check already matches.
    private static let maximumFormatSettleAttempts = 10
    private static let formatSettleDelay: TimeInterval = 0.025

    override init() {
        let current = SFSpeechRecognizer(locale: Locale.current)
        let english = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
        if let current, current.isAvailable {
            self.recognizer = current
        } else {
            self.recognizer = english
        }
        super.init()
    }

    /// First tap. Requests speech and microphone access, then starts one raw
    /// recognition segment. On-device recognition is required whenever Apple
    /// reports that the locale supports it.
    func start() async {
        guard phase == .idle, !Task.isCancelled else { return }
        errorMessage = nil
        startGeneration += 1
        let generation = startGeneration
        phase = .starting
        transcript = ""
        acceptedText = ""
        partialText = ""
        elapsed = 0
        elapsedBeforeSegment = 0

        let speechAllowed = await requestSpeechAuthorization()
        guard !Task.isCancelled, generation == startGeneration, phase == .starting else {
            resetAbandonedStart(generation: generation)
            return
        }
        guard speechAllowed, SFSpeechRecognizer.authorizationStatus() == .authorized else {
            fail("Speech recognition is off for Posterior. Enable it in Settings to transcribe notes.")
            return
        }

        let microphoneAllowed = await requestMicrophoneAuthorization()
        guard !Task.isCancelled, generation == startGeneration, phase == .starting else {
            resetAbandonedStart(generation: generation)
            return
        }
        guard microphoneAllowed else {
            fail("Microphone access is off for Posterior. Enable it in Settings to transcribe notes.")
            return
        }

        guard let recognizer, recognizer.isAvailable else {
            fail("Speech recognition isn’t available on this device right now.")
            return
        }
        guard generation == startGeneration, phase == .starting else {
            resetAbandonedStart(generation: generation)
            return
        }

        onWillStartAudio?()
        guard generation == startGeneration, phase == .starting else { return }
        do {
            try beginAudioSegment(using: recognizer)
            phase = .recording
            startTimer()
        } catch {
            #if DEBUG
            OpenLog.stage("speech.start.failed \(error)")
            #endif
            fail("The microphone couldn’t start. Check that no other app is using it.")
        }
    }

    func pause() {
        guard phase == .recording else { return }
        acceptPartial()
        freezeElapsed()
        stopAudioSegment()
        phase = .paused
    }

    func resume() {
        guard phase == .paused else { return }
        guard SFSpeechRecognizer.authorizationStatus() == .authorized else {
            errorMessage = "Speech recognition is off for Posterior. Enable it in Settings to transcribe notes."
            return
        }
        guard let recognizer, recognizer.isAvailable else {
            errorMessage = "Speech recognition isn’t available on this device right now."
            return
        }
        errorMessage = nil
        onWillStartAudio?()
        do {
            try beginAudioSegment(using: recognizer)
            phase = .recording
            startTimer()
        } catch {
            #if DEBUG
            OpenLog.stage("speech.resume.failed \(error)")
            #endif
            failPreserving("The microphone couldn’t start. Your text is kept; tap End to add it or try again.")
        }
    }

    /// Ends the current recording and returns the raw transcript. The caller
    /// appends it to the selected entry. An empty string means there was
    /// nothing to commit.
    @discardableResult
    func end() -> String {
        guard phase == .recording || phase == .paused else {
            if phase == .starting {
                discard()
            }
            return ""
        }
        if phase == .recording {
            acceptPartial()
            freezeElapsed()
        }
        let result = transcript
        stopAudioSegment()
        timerTask?.cancel()
        timerTask = nil
        phase = .idle
        errorMessage = nil
        resetRecordingState()
        return result
    }

    /// Throws away the current recording without touching any saved entry.
    func discard() {
        if phase == .starting {
            startGeneration += 1
        }
        stopAudioSegment()
        timerTask?.cancel()
        timerTask = nil
        phase = .idle
        errorMessage = nil
        resetRecordingState()
    }

    private func fail(_ message: String) {
        stopAudioSegment()
        timerTask?.cancel()
        timerTask = nil
        phase = .idle
        errorMessage = message
    }

    /// Stops the audio segment but keeps the paused transcript the user can
    /// still commit with End.
    private func failPreserving(_ message: String) {
        stopAudioSegment()
        timerTask?.cancel()
        timerTask = nil
        phase = .paused
        errorMessage = message
    }

    /// A cancelled or discarded start leaves `.starting` behind only when the
    /// generation still belongs to this task. A newer start or discard already
    /// owns the state in that case.
    private func resetAbandonedStart(generation: Int) {
        guard generation == startGeneration, phase == .starting else { return }
        phase = .idle
        errorMessage = nil
    }

    private func beginAudioSegment(using recognizer: SFSpeechRecognizer) throws {
        // A previous segment may have failed between starting and being torn
        // down. Clear any leftover engine, tap, task and session first so the
        // new segment owns exactly one of each.
        stopAudioSegment()
        let session = AVAudioSession.sharedInstance()
        // Narration may have left its paused playback session active. Release
        // our app's session before taking it over for recording; nothing is
        // resumed automatically when recording ends.
        try? session.setActive(false, options: .notifyOthersOnDeactivation)
        sessionActivatedBySpeech = false
        try session.setCategory(.record, mode: .measurement, options: [])
        try session.setActive(true)
        sessionActivatedBySpeech = true

        guard session.isInputAvailable else {
            throw SpeechTranscriberError.noAudioInput
        }

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.taskHint = .dictation
        if recognizer.supportsOnDeviceRecognition {
            request.requiresOnDeviceRecognition = true
        }
        let sink = SpeechBufferSink(request: request)
        bufferSink = sink

        recognitionGeneration += 1
        let generation = recognitionGeneration
        recognitionTask = recognizer.recognitionTask(with: request) { [weak self] result, error in
            let text = result?.bestTranscription.formattedString
            let isFinal = result?.isFinal ?? false
            let failed = error != nil
            if let error {
                #if DEBUG
                OpenLog.stage("speech.recognition.failed \(error)")
                #endif
            }
            Task { @MainActor [weak self] in
                self?.handleRecognition(
                    text: text,
                    isFinal: isFinal,
                    failed: failed,
                    generation: generation
                )
            }
        }

        let segment = try makeReadyEngine(session: session)
        let engine = segment.engine
        audioEngine = engine
        let input = engine.inputNode
        if hasInstalledTap {
            input.removeTap(onBus: 0)
            hasInstalledTap = false
        }
        // Use the exact format that was validated against the input node's
        // hardware format moments ago.
        input.installTap(onBus: 0, bufferSize: 1024, format: segment.format) { buffer, _ in
            sink.append(buffer)
        }
        hasInstalledTap = true
        engine.prepare()
        try engine.start()
    }

    /// A fresh engine is created only after the recording session is active,
    /// then it waits (bounded) for the input node's format to agree with the
    /// session rate and the tap format. Creating an engine before a playback to
    /// record rate switch caches a stale format; installing a tap with that
    /// format raises an uncatchable NSException. A permanently unusual route is
    /// allowed through only when its hardware and tap formats already agree.
    private func makeReadyEngine(
        session: AVAudioSession
    ) throws -> (engine: AVAudioEngine, format: AVAudioFormat) {
        for attempt in 0..<Self.maximumFormatSettleAttempts {
            guard session.isInputAvailable else {
                throw SpeechTranscriberError.noAudioInput
            }
            let engine = AVAudioEngine()
            let input = engine.inputNode
            let hardware = input.inputFormat(forBus: 0)
            let tap = input.outputFormat(forBus: 0)
            let formatsAreTappable = hardware.sampleRate > 0
                && hardware.channelCount > 0
                && tap.sampleRate > 0
                && tap.channelCount > 0
                && abs(hardware.sampleRate - tap.sampleRate) <= 1
                && hardware.channelCount == tap.channelCount
            let sessionRateMatches = abs(hardware.sampleRate - session.sampleRate) <= 1

            if formatsAreTappable,
               sessionRateMatches || attempt == Self.maximumFormatSettleAttempts - 1 {
                return (engine, tap)
            }
            engine.stop()
            if attempt < Self.maximumFormatSettleAttempts - 1 {
                Thread.sleep(forTimeInterval: Self.formatSettleDelay)
            }
        }
        throw SpeechTranscriberError.noAudioInput
    }

    private func stopAudioSegment() {
        recognitionGeneration += 1
        if let engine = audioEngine {
            if engine.isRunning {
                engine.stop()
            }
            if hasInstalledTap {
                engine.inputNode.removeTap(onBus: 0)
            }
            audioEngine = nil
        }
        hasInstalledTap = false
        bufferSink?.request.endAudio()
        bufferSink = nil
        recognitionTask?.cancel()
        recognitionTask = nil
        if sessionActivatedBySpeech {
            do {
                try AVAudioSession.sharedInstance().setActive(
                    false,
                    options: .notifyOthersOnDeactivation
                )
            } catch {
                #if DEBUG
                OpenLog.stage("speech.session.release.failed \(error)")
                #endif
            }
            sessionActivatedBySpeech = false
        }
    }

    private func handleRecognition(
        text: String?,
        isFinal: Bool,
        failed: Bool,
        generation: Int
    ) {
        guard generation == recognitionGeneration, phase == .recording else { return }
        if let text {
            partialText = text
            transcript = Self.join(acceptedText, partialText)
        }

        if failed {
            freezeElapsed()
            acceptPartial()
            stopAudioSegment()
            errorMessage = transcript.isEmpty
                ? "Transcription stopped unexpectedly. Tap Transcribe to try again."
                : "Transcription stopped unexpectedly. Your text is kept; tap End to add it."
            if transcript.isEmpty {
                phase = .idle
                resetRecordingState()
            } else {
                phase = .paused
            }
            return
        }

        if isFinal {
            freezeElapsed()
            acceptPartial()
            stopAudioSegment()
            phase = .paused
        }
    }

    private func acceptPartial() {
        acceptedText = transcript
        partialText = ""
    }

    private func freezeElapsed() {
        guard phase == .recording else { return }
        elapsedBeforeSegment += max(0, Date().timeIntervalSince(segmentStart))
        elapsed = elapsedBeforeSegment
        timerTask?.cancel()
        timerTask = nil
    }

    private func startTimer() {
        timerTask?.cancel()
        segmentStart = Date()
        timerTask = Task { [weak self] in
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: .milliseconds(200))
                } catch {
                    return
                }
                guard let self, self.phase == .recording else { return }
                self.elapsed = self.elapsedBeforeSegment + max(0, Date().timeIntervalSince(self.segmentStart))
            }
        }
    }

    private func resetRecordingState() {
        acceptedText = ""
        partialText = ""
        transcript = ""
        elapsed = 0
        elapsedBeforeSegment = 0
    }

    private func requestSpeechAuthorization() async -> Bool {
        await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status == .authorized)
            }
        }
    }

    private func requestMicrophoneAuthorization() async -> Bool {
        await withCheckedContinuation { continuation in
            AVAudioApplication.requestRecordPermission { granted in
                continuation.resume(returning: granted)
            }
        }
    }

    private static func join(_ left: String, _ right: String) -> String {
        if left.isEmpty { return right }
        if right.isEmpty { return left }
        return left + " " + right
    }
}

private enum SpeechTranscriberError: Error, Sendable {
    case noAudioInput
}
