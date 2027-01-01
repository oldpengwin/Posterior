import AVFoundation
import Foundation
import Observation

enum NoiseType: String, CaseIterable, Hashable, Identifiable, Sendable {
    case white
    case grey
    case brown

    var id: String { rawValue }

    var title: String {
        switch self {
        case .white: return "White"
        case .grey: return "Grey"
        case .brown: return "Brown"
        }
    }
}

@MainActor
@Observable
final class NoiseController {
    var isPlaying = false
    var remaining: TimeInterval?
    var errorMessage: String?

    @ObservationIgnored private let settings: SettingsStore
    @ObservationIgnored private var player: AVAudioPlayer?
    @ObservationIgnored private var timerTask: Task<Void, Never>?

    init(settings: SettingsStore) {
        self.settings = settings
    }

    var selectedType: NoiseType {
        NoiseType(rawValue: settings.noiseType) ?? .white
    }

    func toggle() {
        if isPlaying {
            stop()
        } else {
            start()
        }
    }

    func start() {
        stop()
        guard let url = Bundle.main.url(
            forResource: selectedType.rawValue,
            withExtension: "wav",
            subdirectory: "Noise"
        ) else {
            errorMessage = "The reading-noise loops are missing from this build."
            return
        }

        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try session.setActive(true)

            let player = try AVAudioPlayer(contentsOf: url)
            player.numberOfLoops = -1
            player.volume = Float(settings.noiseVolume)
            player.prepareToPlay()
            guard player.play() else {
                errorMessage = "Reading noise could not start."
                return
            }

            self.player = player
            isPlaying = true
            errorMessage = nil
            startTimer()
        } catch {
            player = nil
            isPlaying = false
            errorMessage = "Reading noise could not start."
        }
    }

    func stop() {
        timerTask?.cancel()
        timerTask = nil
        remaining = nil
        player?.stop()
        player = nil
        isPlaying = false
        do {
            try AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        } catch {
            // Playback has already stopped; a refused deactivation is not user-facing.
        }
    }

    func setVolume(_ value: Double) {
        let clamped = min(max(value, 0), 1)
        settings.noiseVolume = clamped
        player?.volume = Float(clamped)
    }

    func refreshTimer() {
        guard isPlaying else { return }
        startTimer()
    }

    private func startTimer() {
        timerTask?.cancel()
        timerTask = nil
        remaining = nil

        let minutes = settings.noiseTimerMinutes
        guard minutes > 0 else { return }
        remaining = TimeInterval(minutes * 60)

        timerTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                if Task.isCancelled { break }
                guard let self, self.isPlaying, let current = self.remaining else { break }
                let next = current - 1
                if next <= 0 {
                    self.stop()
                    break
                }
                self.remaining = next
            }
        }
    }
}
