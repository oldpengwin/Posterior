#!/usr/bin/env python3
"""Run the platform-independent PosteriorCore tests on any Swift host.

Also compiles the pure note-dictation state machine from
App/Sources/SpeechTranscriber.swift with the same assertions the iOS test
target runs, so the host without Speech or AVFoundation still exercises the
permission copy, recognition-mode choice, transcript accumulation, format
validation and recognition-result decisions.
"""

import re
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PACKAGE = ROOT / "Packages" / "PosteriorCore"
SPEECH_SOURCE = ROOT / "App" / "Sources" / "SpeechTranscriber.swift"
SPEECH_CHECKS = ROOT / "Tests" / "PosteriorTests" / "NoteSpeechLogicChecks.swift"
SPEECH_BEGIN = "// SPEECH-LOGIC-BEGIN"
SPEECH_END = "// SPEECH-LOGIC-END"


def run_core_tests() -> int:
    # The core suite is XCTest-only. On the Windows Swift toolchain an empty
    # Swift Testing run makes `swift test` exit 1 even when every XCTest passes;
    # disabling that empty runner keeps the exit code meaningful.
    return subprocess.call([
        "swift",
        "test",
        "--disable-swift-testing",
        "--package-path",
        str(PACKAGE),
    ])


def extract_speech_logic(source: str):
    start = source.find(SPEECH_BEGIN)
    if start == -1:
        return None
    end = source.find(SPEECH_END, start + len(SPEECH_BEGIN))
    if end == -1:
        return None
    return source[start + len(SPEECH_BEGIN):end]


def strip_test_imports(source: str) -> str:
    # The checks import the app module in Xcode. In this harness the pure
    # policy is compiled into the harness's own module, so only Foundation is
    # imported once at the top.
    return re.sub(
        r"(?m)^\s*(?:@testable\s+)?import\s+(?:Posterior|Foundation)\s*$",
        "",
        source,
    )


def run_note_speech_logic_checks() -> int:
    try:
        source = SPEECH_SOURCE.read_text(encoding="utf-8")
        checks = SPEECH_CHECKS.read_text(encoding="utf-8")
    except OSError as error:
        print(f"note speech logic checks: cannot read source: {error}")
        return 1

    logic = extract_speech_logic(source)
    if logic is None:
        print("note speech logic checks: SPEECH-LOGIC markers are missing")
        return 1

    harness = (
        "import Foundation\n\n"
        + logic
        + "\n\n"
        + strip_test_imports(checks)
        + "\n"
        + """
let failures = NoteSpeechLogicChecks.failures()
if failures.isEmpty {
    print("note speech pure logic: all checks passed")
} else {
    for failure in failures {
        print("FAIL: \\(failure)")
    }
    fatalError("note speech pure logic checks failed")
}
"""
    )

    with tempfile.TemporaryDirectory(prefix="posterior-speech-") as directory:
        root = Path(directory)
        source_file = root / "main.swift"
        executable = root / (
            "speech-checks.exe" if sys.platform == "win32" else "speech-checks"
        )
        source_file.write_text(harness, encoding="utf-8")
        compile_result = subprocess.call([
            "swiftc",
            "-o",
            str(executable),
            str(source_file),
        ])
        if compile_result != 0:
            return compile_result
        return subprocess.call([str(executable)])


def main() -> int:
    core = run_core_tests()
    if core != 0:
        return core
    print("\nRunning note speech pure-logic checks...", flush=True)
    try:
        return run_note_speech_logic_checks()
    except FileNotFoundError as error:
        print(f"note speech logic checks: could not run swiftc: {error}")
        return 1


if __name__ == "__main__":
    sys.exit(main())
