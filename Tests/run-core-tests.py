#!/usr/bin/env python3
"""Run the platform-independent PosteriorCore tests on any Swift host."""

import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PACKAGE = ROOT / "Packages" / "PosteriorCore"


def main() -> int:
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


if __name__ == "__main__":
    sys.exit(main())
