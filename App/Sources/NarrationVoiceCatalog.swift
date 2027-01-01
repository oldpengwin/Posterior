import AVFoundation
import Foundation

enum NarrationVoiceCatalog {
    static func englishVoices() -> [AVSpeechSynthesisVoice] {
        sorted(AVSpeechSynthesisVoice.speechVoices().filter { $0.language.hasPrefix("en") })
    }

    static func sorted(_ voices: [AVSpeechSynthesisVoice]) -> [AVSpeechSynthesisVoice] {
        voices.sorted { left, right in
            let leftRank = qualityRank(left.quality)
            let rightRank = qualityRank(right.quality)
            if leftRank != rightRank { return leftRank > rightRank }
            if (left.language == "en-US") != (right.language == "en-US") {
                return left.language == "en-US"
            }
            return left.name.localizedCaseInsensitiveCompare(right.name) == .orderedAscending
        }
    }

    static func resolve(identifier: String?) -> AVSpeechSynthesisVoice? {
        let voices = englishVoices()
        if let identifier, let selected = voices.first(where: { $0.identifier == identifier }) {
            return selected
        }
        return voices.first
    }

    static func displayName(for voice: AVSpeechSynthesisVoice) -> String {
        "\(voice.name) — \(qualityName(voice.quality)), \(voice.language)"
    }

    static func qualityName(_ quality: AVSpeechSynthesisVoiceQuality) -> String {
        switch quality {
        case .premium: return "Premium"
        case .enhanced: return "Enhanced"
        case .default: return "Compact"
        @unknown default: return "Standard"
        }
    }

    private static func qualityRank(_ quality: AVSpeechSynthesisVoiceQuality) -> Int {
        switch quality {
        case .premium: return 3
        case .enhanced: return 2
        case .default: return 1
        @unknown default: return 0
        }
    }
}
