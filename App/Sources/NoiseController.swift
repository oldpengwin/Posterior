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
        // Changing type or restarting stops only this player. The shared
        // AVAudioSession may be owned by narration, so tearing the session
        // down here would silence the narrator. The coordinator owns the
        // category; noise deliberately shares narration's voice/ducking
        // configuration so joining the two players never reconfigures the
        // session while this loop is live.
        stopPlayer()
        guard let url = Bundle.main.url(
            forResource: selectedType.rawValue,
            withExtension: "wav",
            subdirectory: "Noise"
        ) else {
            AppAudioSessionCoordinator.noiseDidStop()
            errorMessage = "The reading-noise loops are missing from this build."
            return
        }
        guard AppAudioSessionCoordinator.noiseDidStart() else {
            // A failed activation must not leave a phantom noise owner that
            // would keep the session alive and ducked forever.
            AppAudioSessionCoordinator.noiseDidStop()
            errorMessage = "Reading noise could not start."
            return
        }

        do {
            let player = try AVAudioPlayer(contentsOf: url)
            player.numberOfLoops = -1
            player.volume = Float(settings.noiseVolume)
            player.prepareToPlay()
            guard player.play() else {
                AppAudioSessionCoordinator.noiseDidStop()
                errorMessage = "Reading noise could not start."
                return
            }

            self.player = player
            isPlaying = true
            errorMessage = nil
            startTimer()
        } catch {
            AppAudioSessionCoordinator.noiseDidStop()
            player = nil
            isPlaying = false
            errorMessage = "Reading noise could not start."
        }
    }

    func stop() {
        stopPlayer()
        AppAudioSessionCoordinator.noiseDidStop()
    }

    /// Stops this controller's player and timer without touching the shared
    /// session. `start()` uses it to replace the loop; `stop()` follows it with
    /// the coordinator call that releases this owner.
    private func stopPlayer() {
        timerTask?.cancel()
        timerTask = nil
        remaining = nil
        player?.stop()
        player = nil
        isPlaying = false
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
