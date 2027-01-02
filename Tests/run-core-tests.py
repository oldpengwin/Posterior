#!/usr/bin/env python3
"""Run the platform-independent PosteriorCore tests on any Swift host."""

import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PACKAGE = ROOT / "Packages" / "PosteriorCore"


def main() -> int:
    return subprocess.call(["swift", "test", "--package-path", str(PACKAGE)])


if __name__ == "__main__":
    sys.exit(main())
