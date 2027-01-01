"""Rebuild the demo WAVs from local Freesound CC0 HQ previews named <id>.mp3.

Usage: python3 tools/prepare_demo_audio.py /path/to/previews
Requires NumPy and ffmpeg. See demo/audio/SOURCES.txt for sources and licensing.
"""
import argparse
from pathlib import Path
import subprocess
import wave

import numpy as np

RATE = 48000
AUDIO = Path(__file__).resolve().parents[1] / "demo" / "audio"


def read(root, number, channels=1, cutoff=50):
    cmd = ["ffmpeg", "-v", "error", "-xerror", "-i", str(root / f"{number}.mp3"),
           "-ac", str(channels), "-ar", str(RATE), "-af", f"highpass=f={cutoff}",
           "-f", "f32le", "-"]
    return np.frombuffer(subprocess.check_output(cmd), "<f4").reshape(-1, channels).astype(float)


def loop(data, start, length, overlap):
    start, count, n = [round(t * RATE) for t in (start, length, overlap)]
    segment = data[start:start + count + n]
    if len(segment) != count + n or not 0 < n < count:
        raise ValueError("Insufficient recording length")
    out = segment[n:].copy()
    angle = np.linspace(0, np.pi / 2, n)[:, None]
    out[-n:] = segment[-n:] * np.cos(angle) + segment[:n] * np.sin(angle)
    return out


def gain(data, rms):
    return data * (10 ** (rms / 20) / np.sqrt(np.mean(data ** 2)))


def fade(data, seconds):
    n = round(RATE * seconds)
    data[:n] *= np.linspace(0, 1, n)[:, None]
    data[-n:] *= np.linspace(1, 0, n)[:, None]
    return data


def write(name, samples):
    if not np.isfinite(samples).all() or np.max(np.abs(samples)) > 1:
        raise ValueError(name)
    with wave.open(str(AUDIO / f"{name}.wav"), "wb") as wav:
        wav.setparams((samples.shape[1], 2, RATE, 0, "NONE", "not compressed"))
        wav.writeframes(np.rint(samples * 32767).astype("<i2").tobytes())


def bed(name, samples, rms, ceiling):
    # Bound isolated transients without per-ear or per-block normalization.
    write(name, ceiling * np.tanh(gain(samples, rms) / ceiling))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("previews", type=Path)
    root = parser.parse_args().previews
    for name, number, peak, duration in [
        ("footstep", 421134, 0.60, 0.36), ("wood", 421153, 0.47, 0.16),
        ("shoot_01", 212607, 0.38, 0.58), ("shoot_02", 257963, 0.48, 1.35),
        ("pickup", 646671, 0.38, 1.24),
    ]:
        samples = read(root, number)
        samples /= np.max(abs(samples))
        start = np.flatnonzero(abs(samples[:, 0]) > 0.025)[0]
        x = samples[start:start + round(duration * RATE)]
        write(name, fade(x, 0.0004) * peak)

    bed("music_loop", loop(read(root, 518637, 2, 85), 5, 14, 1), -18, 0.51)
    creek = read(root, 231536)
    bed("orbit", loop(creek, 3, 6, 0.25), -22, 0.36)
    # The direction probe needs comparable peaks within each 450 ms window.
    bed("current", loop(creek, 5, 0.36, 0.04), -17, 0.52)
    bed("fire", loop(read(root, 813328), 2, 5, 0.3), -18, 0.57)
    bed("engine", loop(read(root, 482664, 1, 30), 0.1, 4.5, 0.12), -16, 0.58)
    static = gain(loop(read(root, 701330, 1, 200), 0.1, 3.4, 0.18), -19)
    beep = fade(gain(read(root, 369867)[:4800], -18), 0.01)
    for at in (0.35, 2.6, 2.78):
        start = round(at * RATE)
        static[start:start + len(beep)] += beep
    write("radio", 0.55 * np.tanh(static / 0.55))


if __name__ == "__main__":
    main()
