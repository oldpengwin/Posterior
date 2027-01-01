#!/usr/bin/env python3
"""Generate the three reading-noise loops shipped by Posterior.

White has a flat spectrum. Brown is 1/f amplitude (1/f^2 power). Grey uses
the inverse of the A-weighting curve so equal-loudness content is the design
target. Each loop is a periodic inverse FFT, which makes the 12-second loop
seamless instead of producing a click at the wrap point.
"""

from pathlib import Path
import wave

import numpy as np

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "App" / "Resources" / "Noise"
SR = 22_050
SECONDS = 12
SEED = 271_828_182


def a_weighting_db(freqs: np.ndarray) -> np.ndarray:
    f2 = freqs * freqs
    numerator = (12_194.0 ** 2) * f2 * f2
    denominator = (
        (f2 + 20.6 ** 2)
        * np.sqrt((f2 + 107.7 ** 2) * (f2 + 737.9 ** 2))
        * (f2 + 12_194.0 ** 2)
    )
    response = numerator / np.maximum(denominator, 1e-30)
    return 20.0 * np.log10(np.maximum(response, 1e-30)) + 2.0


def render(kind: str, rng: np.random.Generator) -> np.ndarray:
    count = SR * SECONDS
    freqs = np.fft.rfftfreq(count, d=1.0 / SR)
    phases = rng.uniform(0.0, 2.0 * np.pi, len(freqs))

    if kind == "white":
        amplitude = np.ones_like(freqs)
    elif kind == "brown":
        amplitude = 1.0 / np.maximum(freqs, 1.0)
    elif kind == "grey":
        # Inverse A-weighting, clamped below 30 Hz and gently above 12 kHz.
        inverse = np.power(10.0, -a_weighting_db(np.maximum(freqs, 1.0)) / 20.0)
        inverse *= 1.0 / np.sqrt(1.0 + (30.0 / np.maximum(freqs, 1.0)) ** 8)
        inverse *= 1.0 / np.sqrt(1.0 + (freqs / 12_000.0) ** 8)
        amplitude = inverse
    else:
        raise ValueError(kind)

    amplitude[0] = 0.0
    spectrum = amplitude * np.exp(1j * phases)
    noise = np.fft.irfft(spectrum, n=count)

    # Keep a comfortable headroom while equalizing the three beds roughly to
    # the same RMS. A peak cap keeps brown's slow excursions from clipping.
    rms = float(np.sqrt(np.mean(noise * noise)))
    if rms > 0:
        noise = noise * (0.20 / rms)
    peak = float(np.max(np.abs(noise)))
    if peak > 0.86:
        noise = noise * (0.86 / peak)
    return np.clip(noise, -0.98, 0.98)


def write(path: Path, samples: np.ndarray) -> None:
    pcm = np.int16(np.round(samples * 32_767.0))
    with wave.open(str(path), "wb") as handle:
        handle.setnchannels(1)
        handle.setsampwidth(2)
        handle.setframerate(SR)
        handle.writeframes(pcm.tobytes())


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    for index, kind in enumerate(("white", "grey", "brown")):
        rng = np.random.default_rng(SEED + index)
        samples = render(kind, rng)
        destination = OUT / f"{kind}.wav"
        write(destination, samples)
        print(f"{destination} {destination.stat().st_size} bytes")


if __name__ == "__main__":
    main()
