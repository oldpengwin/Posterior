import AVFoundation
import Foundation

struct RenderedNarration: Sendable {
    let fileURL: URL
    let duration: TimeInterval
}

enum NarrationRenderError: Error, Equatable {
    case timedOut
}

/// Renders one bounded narration chunk to a local PCM file. Chunk planning
/// lives in `NarrationPlanner`; the controller calls this once per chunk so
/// playback can start after the first file is ready while later files
/// synthesize in the background. Live `AVSpeechSynthesizer` speech does not
/// make the app the system Now Playing app, so the Lock Screen and Control
/// Center can lose the controls. Playing a real file through `AVAudioPlayer`
/// gives the system a media item to control.
enum NarrationAudioRenderer {
    static func render(
        text: String,
        voiceIdentifier: String?,
        speed: Double,
        pitch: Double,
        timeout: Duration = .seconds(300)
    ) async throws -> RenderedNarration {
        let run = NarrationRenderRun(
            text: text,
            voiceIdentifier: voiceIdentifier,
            speed: speed,
            pitch: pitch
        )
        return try await withTaskCancellationHandler {
            try await withThrowingTaskGroup(of: RenderedNarration.self) { group in
                group.addTask {
                    try await withCheckedThrowingContinuation { continuation in
                        run.start(resuming: continuation)
                    }
                }
                group.addTask {
                    try await Task.sleep(for: timeout)
                    run.cancel()
                    throw NarrationRenderError.timedOut
                }
                defer { group.cancelAll() }
                guard let result = try await group.next() else {
                    throw NarrationRenderError.timedOut
                }
                return result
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
        let scaledRate = AVSpeechUtteranceDefaultSpeechRate * Float(speed)
        utterance.rate = min(
            max(scaledRate, AVSpeechUtteranceMinimumSpeechRate),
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
            let continuation = lock.withLock { takeContinuation() }
            if let continuation {
                finish(continuation, with: .failure(CocoaError(.fileReadCorruptFile)))
            }
            return
        }

        let ending: (
            CheckedContinuation<RenderedNarration, Error>,
            Result<RenderedNarration, Error>
        )? = lock.withLock {
            guard continuation != nil else { return nil }
            if pcm.frameLength == 0 {
                let outcome: Result<RenderedNarration, Error>
                if file != nil, let format, totalFrames > 0 {
                    outcome = .success(RenderedNarration(
                        fileURL: url,
                        duration: Double(totalFrames) / format.sampleRate
                    ))
                } else {
                    outcome = .failure(CocoaError(.fileNoSuchFile))
                }
                guard let continuation = takeContinuation() else { return nil }
                return (continuation, outcome)
            }
            do {
                try write(pcm)
                return nil
            } catch {
                guard let continuation = takeContinuation() else { return nil }
                return (continuation, .failure(error))
            }
        }
        if let (continuation, outcome) = ending {
            finish(continuation, with: outcome)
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
