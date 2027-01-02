import Foundation
import Observation
import SwiftUI

@MainActor
@Observable
final class SettingsStore {
    enum Appearance: String, CaseIterable, Identifiable, Sendable {
        case system
        case light
        case dark

        var id: String { rawValue }

        var title: String {
            switch self {
            case .system: return "System"
            case .light: return "Light"
            case .dark: return "Dark"
            }
        }

        var colorScheme: ColorScheme? {
            switch self {
            case .system: return nil
            case .light: return .light
            case .dark: return .dark
            }
        }
    }

    var appearance: Appearance {
        didSet { defaults.set(appearance.rawValue, forKey: Keys.appearance) }
    }

    var rsvpWPM: Int {
        didSet { defaults.set(rsvpWPM, forKey: Keys.rsvpWPM) }
    }

    var readerFontSize: Double {
        didSet { defaults.set(readerFontSize, forKey: Keys.readerFontSize) }
    }

    var readerLineSpacing: Double {
        didSet { defaults.set(readerLineSpacing, forKey: Keys.readerLineSpacing) }
    }

    var dyslexiaMode: Bool {
        didSet {
            defaults.set(dyslexiaMode, forKey: Keys.dyslexiaMode)
            AppTypography.dyslexiaEnabled = dyslexiaMode
        }
    }

    var focusLineEnabled: Bool {
        didSet { defaults.set(focusLineEnabled, forKey: Keys.focusLineEnabled) }
    }

    var speechVoiceIdentifier: String? {
        didSet {
            if let speechVoiceIdentifier {
                defaults.set(speechVoiceIdentifier, forKey: Keys.speechVoiceIdentifier)
            } else {
                defaults.removeObject(forKey: Keys.speechVoiceIdentifier)
            }
        }
    }

    var speechSpeed: Double {
        didSet { defaults.set(speechSpeed, forKey: Keys.speechSpeed) }
    }

    var speechPitch: Double {
        didSet { defaults.set(speechPitch, forKey: Keys.speechPitch) }
    }

    var noiseType: String {
        didSet { defaults.set(noiseType, forKey: Keys.noiseType) }
    }

    var noiseVolume: Double {
        didSet { defaults.set(noiseVolume, forKey: Keys.noiseVolume) }
    }

    var noiseTimerMinutes: Int {
        didSet { defaults.set(noiseTimerMinutes, forKey: Keys.noiseTimerMinutes) }
    }

    var colorScheme: ColorScheme? {
        appearance.colorScheme
    }

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.appearance = Appearance(rawValue: defaults.string(forKey: Keys.appearance) ?? "") ?? .system
        self.rsvpWPM = min(max(defaults.object(forKey: Keys.rsvpWPM) as? Int ?? 300, 150), 900)
        self.readerFontSize = min(max(defaults.object(forKey: Keys.readerFontSize) as? Double ?? 19, 15), 26)
        self.readerLineSpacing = min(max(defaults.object(forKey: Keys.readerLineSpacing) as? Double ?? 1.65, 1.3), 2.3)
        let dyslexiaMode = defaults.bool(forKey: Keys.dyslexiaMode)
        self.dyslexiaMode = dyslexiaMode
        self.focusLineEnabled = defaults.bool(forKey: Keys.focusLineEnabled)
        AppTypography.dyslexiaEnabled = dyslexiaMode
        self.speechVoiceIdentifier = defaults.string(forKey: Keys.speechVoiceIdentifier)
        self.speechSpeed = min(max(defaults.object(forKey: Keys.speechSpeed) as? Double ?? 1.0, 0.5), 2.0)
        self.speechPitch = min(max(defaults.object(forKey: Keys.speechPitch) as? Double ?? 1.0, 0.85), 1.15)
        self.noiseType = defaults.string(forKey: Keys.noiseType) ?? "white"
        self.noiseVolume = min(max(defaults.object(forKey: Keys.noiseVolume) as? Double ?? 0.35, 0), 1)
        self.noiseTimerMinutes = max(defaults.object(forKey: Keys.noiseTimerMinutes) as? Int ?? 0, 0)
    }

    private enum Keys {
        static let appearance = "settings.appearance"
        static let rsvpWPM = "settings.rsvpWPM"
        static let readerFontSize = "settings.readerFontSize"
        static let readerLineSpacing = "settings.readerLineSpacing"
        static let dyslexiaMode = "settings.dyslexiaMode"
        static let focusLineEnabled = "settings.focusLineEnabled"
        static let speechVoiceIdentifier = "settings.speechVoiceIdentifier"
        static let speechSpeed = "settings.speechSpeed"
        static let speechPitch = "settings.speechPitch"
        static let noiseType = "settings.noiseType"
        static let noiseVolume = "settings.noiseVolume"
        static let noiseTimerMinutes = "settings.noiseTimerMinutes"
    }
}
