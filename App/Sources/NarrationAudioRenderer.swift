import AVFoundation
import Foundation

struct RenderedNarration: Sendable {
    let fileURL: URL
    let duration: TimeInterval
}

/// Renders the whole article narration to a local PCM file. Live
/// `AVSpeechSynthesizer` speech does not make the app the system Now Playing
/// app, so the Lock Screen and Control Center can lose the controls. Playing a
/// real file through `AVAudioPlayer` gives the system a media item to control.
enum NarrationAudioRenderer {
    static func render(
        text: String,
        voiceIdentifier: String?,
        speed: Double,
        pitch: Double
    ) async throws -> RenderedNarration {
        let run = NarrationRenderRun(
            text: text,
            voiceIdentifier: voiceIdentifier,
            speed: speed,
            pitch: pitch
        )
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                run.start(resuming: continuation)
            }
        } onCancel: {
            run.cancel()
        }
    }
}

/// One `AVSpeechSynthesizer.write` run. The callback arrives on the
/// synthesizer's queue and ends with an empty buffer; the lock keeps that and
/// cancellation resuming the continuation exactly once.
private final class NarrationRenderRun: @unchecked Sendable {
    private let text: String
    private let voiceIdentifier: String?
    private let speed: Double
    private let pitch: Double
    private let synthesizer = AVSpeechSynthesizer()
    private let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("posterior-narration-\(UUID().uuidString).caf")
    private let lock = NSLock()
    private var continuation: CheckedContinuation<RenderedNarration, Error>?
    private var isCancelled = false
    private var file: AVAudioFile?
    private var format: AVAudioFormat?
    private var totalFrames: AVAudioFramePosition = 0

    init(text: String, voiceIdentifier: String?, speed: Double, pitch: Double) {
        self.text = text
        self.voiceIdentifier = voiceIdentifier
        self.speed = speed
        self.pitch = pitch
    }

    func start(resuming continuation: CheckedContinuation<RenderedNarration, Error>) {
        let cancelled = lock.withLock {
            if !isCancelled { self.continuation = continuation }
            return isCancelled
        }
        guard !cancelled else {
            continuation.resume(throwing: CancellationError())
            return
        }

        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = NarrationVoiceCatalog.resolve(identifier: voiceIdentifier)
        utterance.rate = min(
            max(AVSpeechUtteranceDefaultSpeechRate * speed, AVSpeechUtteranceMinimumSpeechRate),
            AVSpeechUtteranceMaximumSpeechRate
        )
        utterance.pitchMultiplier = Float(min(max(pitch, 0.85), 1.15))
        synthesizer.write(utterance) { [weak self] buffer in
            self?.receive(buffer)
        }
    }

    func cancel() {
        let continuation = lock.withLock {
            isCancelled = true
            return takeContinuation()
        }
        guard let continuation else { return }
        synthesizer.stopSpeaking(at: .immediate)
        finish(continuation, with: .failure(CancellationError()))
    }

    private func receive(_ buffer: AVAudioBuffer) {
        guard let pcm = buffer as? AVAudioPCMBuffer else {
            _ = lock.withLock { takeContinuation() }.map {
                finish($0, with: .failure(CocoaError(.fileReadCorruptFile)))
            }
            return
        }

        if pcm.frameLength == 0 {
            let ending = lock.withLock { () -> (CheckedContinuation<RenderedNarration, Error>?, Result<RenderedNarration, Error>)? in
                guard let continuation = takeContinuation() else { return nil }
                guard file != nil, let format, totalFrames > 0 else {
                    return (continuation, .failure(CocoaError(.fileNoSuchFile)))
                }
                let duration = Double(totalFrames) / format.sampleRate
                let result = RenderedNarration(fileURL: url, duration: duration)
                return (continuation, .success(result))
            }
            if let (continuation, outcome) = ending {
                finish(continuation, with: outcome)
            }
            return
        }

        let failure: Error? = lock.withLock {
            if isCancelled { return CancellationError() }
            do {
                try write(pcm)
                return nil
            } catch {
                return error
            }
        }
        if let failure {
            let continuation = lock.withLock { takeContinuation() }
            if let continuation {
                finish(continuation, with: .failure(failure))
            }
        }
    }

    private func write(_ buffer: AVAudioPCMBuffer) throws {
        if file == nil {
            file = try AVAudioFile(forWriting: url, settings: [
                AVFormatIDKey: kAudioFormatLinearPCM,
                AVSampleRateKey: buffer.format.sampleRate,
                AVNumberOfChannelsKey: buffer.format.channelCount,
                AVLinearPCMBitDepthKey: 16,
                AVLinearPCMIsFloatKey: false,
            ], commonFormat: buffer.format.commonFormat, interleaved: buffer.format.isInterleaved)
            format = file?.processingFormat
        }
        try file?.write(from: buffer)
        totalFrames += AVAudioFramePosition(buffer.frameLength)
    }

    /// Call holding `lock`.
    private func takeContinuation() -> CheckedContinuation<RenderedNarration, Error>? {
        defer { continuation = nil }
        return continuation
    }

    private func finish(
        _ continuation: CheckedContinuation<RenderedNarration, Error>,
        with outcome: Result<RenderedNarration, Error>
    ) {
        lock.withLock { file = nil }
        switch outcome {
        case .success(let result):
            continuation.resume(returning: result)
        case .failure(let error):
            try? FileManager.default.removeItem(at: url)
            continuation.resume(throwing: error)
        }
    }
}
