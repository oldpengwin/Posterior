import Foundation
@testable import Posterior

/// Behavioural checks for the pure part of the dictation state machine. The iOS
/// test target runs them through `NoteSpeechLogicTests`; `Tests/run-core-tests.py`
/// compiles the same checks on a Swift host where Speech and AVFoundation do not
/// exist, so every state transition that can be checked without a device is.
enum NoteSpeechLogicChecks {
    static func failures() -> [String] {
        var failures: [String] = []

        func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
            if !condition() {
                failures.append(message)
            }
        }

        // Phase activity is what the screen uses to disable destructive actions.
        expect(!SpeechTranscriberPhase.idle.isActive, "idle is not active")
        expect(SpeechTranscriberPhase.starting.isActive, "starting is active")
        expect(SpeechTranscriberPhase.recording.isActive, "recording is active")
        expect(SpeechTranscriberPhase.paused.isActive, "paused is active")

        // The recognition plan decides on-device versus server.
        expect(
            SpeechRecognitionPlan.modes(
                supportsOnDevice: true,
                serverAvailable: true,
                preferServer: false
            ) == [.onDevice, .server],
            "on-device is tried first when both services are usable"
        )
        expect(
            SpeechRecognitionPlan.modes(
                supportsOnDevice: true,
                serverAvailable: true,
                preferServer: true
            ) == [.server, .onDevice],
            "a failed on-device model makes the server first while keeping on-device as fallback"
        )
        expect(
            SpeechRecognitionPlan.modes(
                supportsOnDevice: false,
                serverAvailable: true,
                preferServer: false
            ) == [.server],
            "the server service is the only plan without on-device support"
        )
        expect(
            SpeechRecognitionPlan.modes(
                supportsOnDevice: true,
                serverAvailable: false,
                preferServer: false
            ) == [.onDevice],
            "offline devices still try on-device recognition"
        )
        expect(
            SpeechRecognitionPlan.modes(
                supportsOnDevice: true,
                serverAvailable: false,
                preferServer: true
            ) == [.onDevice],
            "prefer-server never hides the only usable service"
        )
        expect(
            SpeechRecognitionPlan.modes(
                supportsOnDevice: false,
                serverAvailable: false,
                preferServer: true
            ).isEmpty,
            "no usable service yields no plan"
        )

        // Partial results replace; accepted segments accumulate.
        var accumulator = SpeechTranscriptAccumulator()
        expect(accumulator.text.isEmpty, "an empty accumulator has no text")
        accumulator.updatePartial("hello")
        expect(accumulator.text == "hello", "a partial becomes the visible transcript")
        accumulator.updatePartial("hello world")
        expect(accumulator.text == "hello world", "a new partial replaces the old partial")
        accumulator.acceptPartial()
        expect(accumulator.accepted == "hello world", "accepting a partial commits it")
        expect(accumulator.partial.isEmpty, "accepting a partial clears the replaceable slot")
        accumulator.updatePartial("again")
        expect(accumulator.text == "hello world again", "the next segment joins the accepted text")
        accumulator.updatePartial("  again  ")
        expect(accumulator.text == "hello world again", "whitespace at a segment seam is not doubled")
        accumulator.updatePartial("short")
        expect(accumulator.text == "hello world short", "a shorter correction replaces the longer partial")
        accumulator.acceptPartial()
        accumulator.updatePartial("")
        expect(accumulator.text == "hello world short", "an empty partial leaves committed words alone")
        accumulator.acceptPartial()
        accumulator.updatePartial("   ")
        expect(accumulator.text == "hello world short", "a whitespace-only partial leaves committed words alone")

        expect(SpeechTranscriptAccumulator.join("", "new") == "new", "joining onto nothing returns the partial")
        expect(SpeechTranscriptAccumulator.join("old", "") == "old", "joining an empty partial returns the accepted text")
        expect(SpeechTranscriptAccumulator.join("old ", " new") == "old new", "the seam is one space")
        expect(
            SpeechTranscriptAccumulator.join("first line\nsecond line", "third")
                == "first line\nsecond line third",
            "internal line breaks in accepted text are preserved"
        )
        expect(SpeechTranscriptAccumulator.join("", "") == "", "two empty pieces join to empty")
        accumulator.reset()
        expect(
            accumulator.text.isEmpty && accumulator.accepted.isEmpty && accumulator.partial.isEmpty,
            "reset clears both slots"
        )

        // A zero format would make installTap raise rather than throw.
        expect(SpeechInputFormatPolicy.isUsable(sampleRate: 48_000, channelCount: 1), "a 48 kHz mono tap is usable")
        expect(SpeechInputFormatPolicy.isUsable(sampleRate: 44_100, channelCount: 2), "a 44.1 kHz stereo tap is usable")
        expect(!SpeechInputFormatPolicy.isUsable(sampleRate: 0, channelCount: 1), "zero sample rate is refused")
        expect(!SpeechInputFormatPolicy.isUsable(sampleRate: 48_000, channelCount: 0), "zero channels is refused")
        expect(!SpeechInputFormatPolicy.isUsable(sampleRate: -48_000, channelCount: 1), "negative sample rate is refused")
        expect(!SpeechInputFormatPolicy.isUsable(sampleRate: .nan, channelCount: 1), "NaN sample rate is refused")
        expect(!SpeechInputFormatPolicy.isUsable(sampleRate: .infinity, channelCount: 1), "infinite sample rate is refused")
        expect(!SpeechInputFormatPolicy.isUsable(sampleRate: 48_000, channelCount: -1), "negative channel count is refused")

        // Permission refusal must always produce a concrete message.
        expect(SpeechPermissionCopy.speechMessage(for: .authorized) == nil, "authorized speech needs no message")
        expect(SpeechPermissionCopy.speechMessage(for: .denied)?.isEmpty == false, "denied speech gets a concrete message")
        expect(SpeechPermissionCopy.speechMessage(for: .restricted)?.isEmpty == false, "restricted speech gets a concrete message")
        expect(SpeechPermissionCopy.speechMessage(for: .notDetermined)?.isEmpty == false, "unresolved speech gets a concrete message")
        expect(SpeechPermissionCopy.microphoneMessage(allowed: true) == nil, "granted microphone needs no message")
        expect(SpeechPermissionCopy.microphoneMessage(allowed: false)?.isEmpty == false, "denied microphone gets a concrete message")

        // Failure, final and partial results choose different transitions.
        expect(
            SpeechRecognitionDecision.decide(hasText: false, isFinal: false, failed: false, hasFallback: true) == .updateTranscript,
            "a partial with no text updates the transcript"
        )
        expect(
            SpeechRecognitionDecision.decide(hasText: true, isFinal: true, failed: false, hasFallback: true) == .acceptAndPause,
            "a final result with words accepts them and pauses"
        )
        expect(
            SpeechRecognitionDecision.decide(hasText: false, isFinal: true, failed: false, hasFallback: true) == .fallBack,
            "an empty final result falls back when another service is available"
        )
        expect(
            SpeechRecognitionDecision.decide(hasText: false, isFinal: true, failed: false, hasFallback: false) == .failEmpty,
            "an empty final result with no fallback is a visible failure"
        )
        expect(
            SpeechRecognitionDecision.decide(hasText: true, isFinal: false, failed: true, hasFallback: true) == .failPreservingText,
            "a failure with words keeps them"
        )
        expect(
            SpeechRecognitionDecision.decide(hasText: false, isFinal: false, failed: true, hasFallback: true) == .fallBack,
            "a failure with no words tries the other service"
        )
        expect(
            SpeechRecognitionDecision.decide(hasText: false, isFinal: false, failed: true, hasFallback: false) == .failEmpty,
            "a failure with no words and no fallback is a visible failure"
        )

        return failures
    }
}
