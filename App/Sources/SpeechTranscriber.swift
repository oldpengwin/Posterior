import AVFoundation
import Foundation
import Observation
import Speech

// MARK: - Pure transcription policy

// SPEECH-LOGIC-BEGIN
enum SpeechTranscriberPhase: Equatable, Sendable {
    case idle
    case starting
    case recording
    case paused

    var isActive: Bool { self != .idle }
}

/// The two services the Speech framework can use. The server service is the
/// framework's default; `requiresOnDeviceRecognition` is the only switch that
/// selects the other one.
enum SpeechRecognitionMode: Equatable, Sendable {
    case onDevice
    case server
}

enum SpeechRecognitionPlan {
    /// The services a new segment may try, in the order it should try them.
    /// On-device is preferred because the app tells the reader recordings stay
    /// on the device when the system supports it. `preferServer` is remembered
    /// only after on-device recognition fails without producing text, so later
    /// segments go straight to the service instead of paying the failed start
    /// again.
    static func modes(
        supportsOnDevice: Bool,
        serverAvailable: Bool,
        preferServer: Bool
    ) -> [SpeechRecognitionMode] {
        let onDevice: [SpeechRecognitionMode] = supportsOnDevice ? [.onDevice] : []
        let server: [SpeechRecognitionMode] = serverAvailable ? [.server] : []
        return preferServer ? server + onDevice : onDevice + server
    }
}

/// Accumulates the recognizer's replaceable partial transcription without
/// duplicating or losing the words accepted from an earlier segment.
struct SpeechTranscriptAccumulator: Equatable, Sendable {
    private(set) var accepted = ""
    private(set) var partial = ""

    var text: String {
        Self.join(accepted, partial)
    }

    mutating func updatePartial(_ value: String) {
        partial = value
    }

    mutating func acceptPartial() {
        accepted = text
        partial = ""
    }

    mutating func reset() {
        accepted = ""
        partial = ""
    }

    /// A segment's partial string replaces the previous partial, so the only
    /// join needed is the seam between an accepted segment and the next one.
    static func join(_ accepted: String, _ partial: String) -> String {
        let left = accepted.trimmingCharacters(in: .whitespacesAndNewlines)
        let right = partial.trimmingCharacters(in: .whitespacesAndNewlines)
        if left.isEmpty { return right }
        if right.isEmpty { return left }
        return left + " " + right
    }
}

enum SpeechInputFormatPolicy {
    /// A tap format is usable only when it has a real rate and channel. A fresh
    /// engine can briefly report zero right after a route change; that is the
    /// condition worth waiting out rather than handing to `installTap`, which
    /// raises an uncatchable exception instead of throwing.
    static func isUsable(sampleRate: Double, channelCount: Int) -> Bool {
        sampleRate.isFinite && sampleRate > 0 && channelCount > 0
    }
}

enum SpeechPermissionOutcome: Equatable, Sendable {
    case authorized
    case denied
    case restricted
    case notDetermined
}

enum SpeechPermissionCopy {
    static func speechMessage(for outcome: SpeechPermissionOutcome) -> String? {
        switch outcome {
        case .authorized:
            return nil
        case .denied, .notDetermined:
            return "Speech recognition is off for Posterior. Turn it on in Settings to transcribe notes."
        case .restricted:
            return "Speech recognition is restricted on this device."
        }
    }

    static func microphoneMessage(allowed: Bool) -> String? {
        allowed ? nil : "Microphone access is off for Posterior. Turn it on in Settings to transcribe notes."
    }
}

enum SpeechRecognitionAction: Equatable, Sendable {
    case updateTranscript
    case acceptAndPause
    case fallBack
    case failPreservingText
    case failEmpty
}

enum SpeechRecognitionDecision {
    /// Decides what a recognition callback means after a segment is running.
    /// A failure with words already on screen keeps them; a failure with no
    /// words tries the other service before giving up; an empty final result is
    /// treated as "this service produced nothing" rather than as a clean stop.
    static func decide(
        hasText: Bool,
        isFinal: Bool,
        failed: Bool,
        hasFallback: Bool
    ) -> SpeechRecognitionAction {
        if failed {
            if hasText { return .failPreservingText }
            return hasFallback ? .fallBack : .failEmpty
        }
        if isFinal {
            if !hasText {
                return hasFallback ? .fallBack : .failEmpty
            }
            return .acceptAndPause
        }
        return .updateTranscript
    }
}
// SPEECH-LOGIC-END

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

/// The configuration the app's shared session had before dictation borrowed it.
/// Capturing the exact category/mode/options lets the narration/noise
/// coordinator's cached configuration keep matching the real session after the
/// microphone closes.
private struct SpeechSessionSnapshot {
    let category: AVAudioSession.Category
    let mode: AVAudioSession.Mode
    let options: AVAudioSession.CategoryOptions
}

@MainActor
@Observable
final class SpeechTranscriber: NSObject {
    var phase: SpeechTranscriberPhase = .idle
    var elapsed: TimeInterval = 0
    var transcript = ""
    var errorMessage: String?
    /// Non-error information the screen can show, such as the switch from an
    /// unavailable on-device model to the server service.
    var noticeMessage: String?

    /// Called immediately before the microphone opens (after permissions), so
    /// the owning screen can silence narration/noise without changing audio
    /// state when a permission is denied.
    @ObservationIgnored var onWillStartAudio: (@MainActor () -> Void)?

    var isActive: Bool { phase.isActive }

    @ObservationIgnored private var recognizer: SFSpeechRecognizer?
    /// A segment always uses a brand-new engine, created only after the
    /// recording session is active. An engine's input node caches the first
    /// format it saw; reusing one across a playback-to-record rate change can
    /// hand `installTap` a stale format and abort the process.
    @ObservationIgnored private var audioEngine: AVAudioEngine?
    @ObservationIgnored private var sessionActivatedBySpeech = false
    @ObservationIgnored private var sessionSnapshot: SpeechSessionSnapshot?
    @ObservationIgnored private var recognitionTask: SFSpeechRecognitionTask?
    @ObservationIgnored private var bufferSink: SpeechBufferSink?
    @ObservationIgnored private var hasInstalledTap = false
    @ObservationIgnored private var timerTask: Task<Void, Never>?
    @ObservationIgnored private var segmentStart = Date()
    @ObservationIgnored private var elapsedBeforeSegment: TimeInterval = 0
    @ObservationIgnored private var accumulator = SpeechTranscriptAccumulator()
    @ObservationIgnored private var startGeneration = 0
    @ObservationIgnored private var recognitionGeneration = 0
    /// Modes still available to the current segment chain. The first entry is
    /// the mode the running task uses; a failure removes it and starts the next.
    @ObservationIgnored private var remainingModes: [SpeechRecognitionMode] = []
    /// Remembered for this transcriber after on-device recognition fails without
    /// text, so the following segments do not repeat the same failed start.
    @ObservationIgnored private var preferServerRecognition = false

    /// Bounded wait for the hardware input rate to settle after the session
    /// switch. In normal use the first check already succeeds.
    private static let maximumFormatSettleAttempts = 10
    private static let formatSettleDelay: TimeInterval = 0.025
    private static let onDeviceFallbackNotice =
        "On-device dictation didn’t produce text, so this note switched to the speech service. Turn on Dictation in Settings to keep dictation on this device."

    override init() {
        recognizer = Self.makeRecognizer()
        super.init()
    }

    /// First tap. Requests speech and microphone access, then starts one raw
    /// recognition segment. On-device recognition is preferred; when it fails
    /// without producing text the segment automatically switches to the server
    /// service instead of recording silence.
    func start() async {
        guard phase == .idle, !Task.isCancelled else { return }
        errorMessage = nil
        noticeMessage = nil
        startGeneration += 1
        let generation = startGeneration
        phase = .starting
        resetRecordingState()

        if SFSpeechRecognizer.authorizationStatus() == .notDetermined {
            _ = await requestSpeechAuthorization()
        }
        guard !Task.isCancelled, generation == startGeneration, phase == .starting else {
            resetAbandonedStart(generation: generation)
            return
        }

        let speechStatus = SFSpeechRecognizer.authorizationStatus()
        if let message = SpeechPermissionCopy.speechMessage(
            for: Self.permissionOutcome(speechStatus)
        ) {
            fail(message)
            return
        }

        let microphoneAllowed = await requestMicrophoneAuthorization()
        guard !Task.isCancelled, generation == startGeneration, phase == .starting else {
            resetAbandonedStart(generation: generation)
            return
        }
        if let message = SpeechPermissionCopy.microphoneMessage(allowed: microphoneAllowed) {
            fail(message)
            return
        }

        guard let selectedRecognizer = usableRecognizer() else {
            fail("Speech recognition isn’t available in this app right now.")
            return
        }
        let modes = SpeechRecognitionPlan.modes(
            supportsOnDevice: selectedRecognizer.supportsOnDeviceRecognition,
            serverAvailable: selectedRecognizer.isAvailable,
            preferServer: preferServerRecognition
        )
        guard !modes.isEmpty else {
            fail("Speech recognition isn’t available right now. Connect to the internet or turn on Dictation in Settings, then try again.")
            return
        }
        if preferServerRecognition, modes.first == .server {
            noticeMessage = Self.onDeviceFallbackNotice
        }
        guard generation == startGeneration, phase == .starting else {
            resetAbandonedStart(generation: generation)
            return
        }

        onWillStartAudio?()
        guard generation == startGeneration, phase == .starting else { return }
        do {
            try beginSegment(using: modes)
            guard generation == startGeneration, phase == .starting else { return }
            phase = .recording
            startTimer()
        } catch {
            #if DEBUG
            OpenLog.stage("speech.start.failed \(error)")
            #endif
            fail("The microphone couldn’t start. Check that no other app is using it, then try again.")
        }
    }

    func pause() {
        guard phase == .recording else { return }
        accumulator.acceptPartial()
        transcript = accumulator.text
        freezeElapsed()
        stopAudioSegment()
        remainingModes.removeAll()
        phase = .paused
    }

    func resume() {
        guard phase == .paused else { return }
        if let message = SpeechPermissionCopy.speechMessage(
            for: Self.permissionOutcome(SFSpeechRecognizer.authorizationStatus())
        ) {
            errorMessage = message
            return
        }
        guard let selectedRecognizer = usableRecognizer() else {
            errorMessage = "Speech recognition isn’t available in this app right now."
            return
        }
        let modes = SpeechRecognitionPlan.modes(
            supportsOnDevice: selectedRecognizer.supportsOnDeviceRecognition,
            serverAvailable: selectedRecognizer.isAvailable,
            preferServer: preferServerRecognition
        )
        guard !modes.isEmpty else {
            errorMessage = "Speech recognition isn’t available right now. Connect to the internet or turn on Dictation in Settings, then try again."
            return
        }
        errorMessage = nil
        if modes.first == .server {
            if preferServerRecognition {
                noticeMessage = Self.onDeviceFallbackNotice
            }
        } else if modes.first == .onDevice {
            noticeMessage = nil
        }
        onWillStartAudio?()
        do {
            try beginSegment(using: modes)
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
    /// nothing to commit; the screen reports that rather than closing silently.
    @discardableResult
    func end() -> String {
        guard phase == .recording || phase == .paused else {
            if phase == .starting {
                discard()
            }
            return ""
        }
        if phase == .recording {
            accumulator.acceptPartial()
            transcript = accumulator.text
            freezeElapsed()
        }
        let result = transcript
        stopAudioSegment()
        timerTask?.cancel()
        timerTask = nil
        remainingModes.removeAll()
        phase = .idle
        errorMessage = nil
        noticeMessage = nil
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
        remainingModes.removeAll()
        phase = .idle
        errorMessage = nil
        noticeMessage = nil
        resetRecordingState()
    }

    private func fail(_ message: String) {
        stopAudioSegment()
        timerTask?.cancel()
        timerTask = nil
        remainingModes.removeAll()
        phase = .idle
        errorMessage = message
        noticeMessage = nil
        resetRecordingState()
    }

    /// Stops the audio segment but keeps the paused transcript the user can
    /// still commit with End.
    private func failPreserving(_ message: String) {
        stopAudioSegment()
        timerTask?.cancel()
        timerTask = nil
        remainingModes.removeAll()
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

    private func beginSegment(using modes: [SpeechRecognitionMode]) throws {
        guard let mode = modes.first else {
            throw SpeechTranscriberError.noRecognitionMode
        }
        remainingModes = modes
        try beginAudioSegment(mode: mode)
    }

    private func beginAudioSegment(mode: SpeechRecognitionMode) throws {
        // A previous segment may have failed between starting and being torn
        // down. Clear any leftover engine, tap, task and session first so the
        // new segment owns exactly one of each.
        stopAudioSegment()
        guard let recognizer else {
            throw SpeechTranscriberError.noRecognizer
        }

        let session = AVAudioSession.sharedInstance()
        // Capture what the shared session was doing before borrowing it. The
        // narration/noise coordinator caches its own configuration; restoring
        // the exact category/mode/options makes that cache true again.
        sessionSnapshot = SpeechSessionSnapshot(
            category: session.category,
            mode: session.mode,
            options: session.categoryOptions
        )
        do {
            try? session.setActive(false, options: .notifyOthersOnDeactivation)
            try session.setCategory(.record, mode: .measurement, options: [])
            try session.setActive(true)
            sessionActivatedBySpeech = true
        } catch {
            restoreSessionAfterSegment()
            throw error
        }

        guard session.isInputAvailable else {
            restoreSessionAfterSegment()
            throw SpeechTranscriberError.noAudioInput
        }

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.taskHint = .dictation
        request.requiresOnDeviceRecognition = mode == .onDevice
        let sink = SpeechBufferSink(request: request)
        bufferSink = sink

        recognitionGeneration += 1
        let generation = recognitionGeneration
        // The handler is built in a nonisolated function so the Speech
        // framework can call it on its own queue. A closure created inside the
        // main-actor class would inherit main-actor isolation and trap there.
        recognitionTask = recognizer.recognitionTask(
            with: request,
            resultHandler: Self.makeRecognitionHandler(owner: self, generation: generation)
        )

        let segment = try makeReadyEngine(session: session)
        let engine = segment.engine
        audioEngine = engine
        let input = engine.inputNode
        if hasInstalledTap {
            input.removeTap(onBus: 0)
            hasInstalledTap = false
        }
        // As with the result handler, the tap block must be nonisolated: it is
        // invoked on the real-time audio render thread.
        input.installTap(
            onBus: 0,
            bufferSize: 1024,
            format: segment.format,
            block: Self.makeTapBlock(sink: sink)
        )
        hasInstalledTap = true
        engine.prepare()
        do {
            try engine.start()
        } catch {
            stopAudioSegment()
            throw error
        }
        guard engine.isRunning else {
            stopAudioSegment()
            throw SpeechTranscriberError.noAudioInput
        }
    }

    /// A fresh engine is created only after the recording session is active.
    /// The tap uses the input node's output format, which is the format the
    /// engine hands downstream. A hard requirement that the input scope, the
    /// output scope and the session all report the same rate would reject valid
    /// routes; only an actually unusable format is retried, then refused.
    private func makeReadyEngine(
        session: AVAudioSession
    ) throws -> (engine: AVAudioEngine, format: AVAudioFormat) {
        for attempt in 0..<Self.maximumFormatSettleAttempts {
            guard session.isInputAvailable else {
                throw SpeechTranscriberError.noAudioInput
            }
            let engine = AVAudioEngine()
            let input = engine.inputNode
            let tapFormat = input.outputFormat(forBus: 0)
            if SpeechInputFormatPolicy.isUsable(
                sampleRate: tapFormat.sampleRate,
                channelCount: Int(tapFormat.channelCount)
            ) {
                return (engine, tapFormat)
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
        restoreSessionAfterSegment()
    }

    private func restoreSessionAfterSegment() {
        let session = AVAudioSession.sharedInstance()
        if sessionActivatedBySpeech {
            do {
                try session.setActive(false, options: .notifyOthersOnDeactivation)
            } catch {
                #if DEBUG
                OpenLog.stage("speech.session.release.failed \(error)")
                #endif
            }
            sessionActivatedBySpeech = false
        }
        if let snapshot = sessionSnapshot {
            do {
                try session.setCategory(
                    snapshot.category,
                    mode: snapshot.mode,
                    options: snapshot.options
                )
            } catch {
                #if DEBUG
                OpenLog.stage("speech.session.restore.failed \(error)")
                #endif
            }
            sessionSnapshot = nil
        }
    }

    private func handleRecognition(
        text: String?,
        isFinal: Bool,
        failed: Bool,
        generation: Int
    ) {
        // Segment setup is synchronous on the main actor and the handler hops
        // back to the main actor, so a callback for this generation cannot run
        // while the phase is still `.starting`; this guard only filters
        // callbacks from a cancelled segment.
        guard generation == recognitionGeneration, phase == .recording else { return }
        if let text {
            accumulator.updatePartial(text)
            transcript = accumulator.text
        }

        let serverCanBeTriedNow = remainingModes.count == 1
            && remainingModes.first == .onDevice
            && (recognizer?.isAvailable ?? false)
        let action = SpeechRecognitionDecision.decide(
            hasText: !transcript.isEmpty,
            isFinal: isFinal,
            failed: failed,
            hasFallback: remainingModes.count > 1 || serverCanBeTriedNow
        )
        switch action {
        case .updateTranscript:
            break
        case .acceptAndPause:
            freezeElapsed()
            accumulator.acceptPartial()
            stopAudioSegment()
            remainingModes.removeAll()
            phase = .paused
        case .fallBack:
            fallBackToNextMode()
        case .failPreservingText:
            freezeElapsed()
            accumulator.acceptPartial()
            stopAudioSegment()
            remainingModes.removeAll()
            phase = .paused
            errorMessage = "Transcription stopped unexpectedly. Your text is kept; tap End to add it."
        case .failEmpty:
            fail("Speech recognition stopped before it transcribed anything. Check your connection and that Dictation is on in Settings, then try again.")
        }
    }

    private func fallBackToNextMode() {
        // The server service may have been reported unavailable when the
        // segment started and become reachable by the time on-device fails.
        // Offer it as a fallback now rather than giving up on a stale check.
        if remainingModes.count == 1,
           remainingModes.first == .onDevice,
           let recognizer,
           recognizer.isAvailable {
            remainingModes.append(.server)
        }
        guard remainingModes.count > 1 else {
            fail("Speech recognition stopped before it transcribed anything. Check your connection and that Dictation is on in Settings, then try again.")
            return
        }
        let previousMode = remainingModes.removeFirst()
        guard let nextMode = remainingModes.first else {
            fail("Speech recognition stopped before it transcribed anything. Check your connection and that Dictation is on in Settings, then try again.")
            return
        }
        freezeElapsed()
        accumulator.acceptPartial()
        stopAudioSegment()
        if nextMode == .onDevice {
            // The notice says the note is using the service, and the service
            // just failed; stop preferring it for the next segment.
            preferServerRecognition = false
            noticeMessage = nil
        } else if previousMode == .onDevice {
            preferServerRecognition = true
            noticeMessage = Self.onDeviceFallbackNotice
        }
        do {
            try beginAudioSegment(mode: nextMode)
            phase = .recording
            startTimer()
        } catch {
            #if DEBUG
            OpenLog.stage("speech.fallback.failed \(error)")
            #endif
            fail("The microphone couldn’t restart for transcription. Check that no other app is using it, then try again.")
        }
    }

    private func usableRecognizer() -> SFSpeechRecognizer? {
        if let recognizer,
           recognizer.supportsOnDeviceRecognition || recognizer.isAvailable {
            return recognizer
        }
        let refreshed = Self.makeRecognizer()
        recognizer = refreshed
        if let refreshed,
           refreshed.supportsOnDeviceRecognition || refreshed.isAvailable {
            return refreshed
        }
        return refreshed
    }

    /// The current locale first, then its language without a region (for a
    /// regional English or other language that Speech does not list directly),
    /// then the US English fallback. The first recognizer that reports either
    /// service wins; the first created recognizer is returned even when
    /// availability has to be rechecked at start time.
    private static func makeRecognizer() -> SFSpeechRecognizer? {
        let current = Locale.current
        var locales: [Locale] = [current]
        if let languageCode = current.language.languageCode?.identifier {
            let language = Locale(identifier: languageCode)
            if language.identifier != current.identifier {
                locales.append(language)
            }
        }
        let english = Locale(identifier: "en-US")
        if !locales.contains(where: { $0.identifier == english.identifier }) {
            locales.append(english)
        }

        var first: SFSpeechRecognizer?
        for locale in locales {
            guard let candidate = SFSpeechRecognizer(locale: locale) else { continue }
            if first == nil { first = candidate }
            if candidate.supportsOnDeviceRecognition || candidate.isAvailable {
                return candidate
            }
        }
        return first
    }

    private static func permissionOutcome(
        _ status: SFSpeechRecognizer.AuthorizationStatus
    ) -> SpeechPermissionOutcome {
        switch status {
        case .authorized:
            return .authorized
        case .denied:
            return .denied
        case .restricted:
            return .restricted
        case .notDetermined:
            return .notDetermined
        default:
            return .denied
        }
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
        accumulator.reset()
        transcript = ""
        elapsed = 0
        elapsedBeforeSegment = 0
    }

    private func requestSpeechAuthorization() async -> Bool {
        await withCheckedContinuation { continuation in
            Self.beginSpeechAuthorization(continuation: continuation)
        }
    }

    /// The permission callbacks are invoked by TCC on its own queue. Keeping
    /// the completion closure inside this nonisolated function means it carries
    /// no main-actor isolation and cannot trap when TCC calls it off the main
    /// thread. The request itself is still issued synchronously on the caller's
    /// (main) thread.
    private nonisolated static func beginSpeechAuthorization(
        continuation: CheckedContinuation<Bool, Never>
    ) {
        SFSpeechRecognizer.requestAuthorization { status in
            continuation.resume(returning: status == .authorized)
        }
    }

    private func requestMicrophoneAuthorization() async -> Bool {
        await withCheckedContinuation { continuation in
            Self.beginMicrophoneAuthorization(continuation: continuation)
        }
    }

    private nonisolated static func beginMicrophoneAuthorization(
        continuation: CheckedContinuation<Bool, Never>
    ) {
        AVAudioApplication.requestRecordPermission { granted in
            continuation.resume(returning: granted)
        }
    }

    /// Builds the recognition callback outside the main actor. Only Sendable
    /// snapshots (text, flags, the generation) cross into the main actor task.
    private nonisolated static func makeRecognitionHandler(
        owner: SpeechTranscriber,
        generation: Int
    ) -> @Sendable (SFSpeechRecognitionResult?, Error?) -> Void {
        { [weak owner] result, error in
            let text = result?.bestTranscription.formattedString
            let isFinal = result?.isFinal ?? false
            let failed = error != nil
            if let error {
                #if DEBUG
                OpenLog.stage("speech.recognition.failed \(error)")
                #endif
            }
            Task { @MainActor [weak owner] in
                owner?.handleRecognition(
                    text: text,
                    isFinal: isFinal,
                    failed: failed,
                    generation: generation
                )
            }
        }
    }

    /// The tap fires on the real-time audio render thread. Build the block in a
    /// nonisolated function so it does not inherit the main actor; it only
    /// appends to the thread-safe request sink.
    private nonisolated static func makeTapBlock(
        sink: SpeechBufferSink
    ) -> AVAudioNodeTapBlock {
        { buffer, _ in
            sink.append(buffer)
        }
    }
}

private enum SpeechTranscriberError: Error, Sendable {
    case noAudioInput
    case noRecognizer
    case noRecognitionMode
}
