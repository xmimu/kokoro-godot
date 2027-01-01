"""One second of deterministic periodic broadband noise, rolled off at high frequencies."""
import math
from pathlib import Path
import random
import struct
import wave

rng = random.Random(928)
rate = 48000
source = [rng.uniform(-1, 1) for _ in range(rate)]
# Sum octave-spaced moving averages, using circular history across the seam.
signal = [0.0] * rate
for length in (1, 2, 4, 8, 16, 32, 64, 128):
    total = sum(source[-length:])
    for i, sample in enumerate(source):
        total += sample - source[i - length]
        signal[i] += total / math.sqrt(length)
dc = sum(signal) / rate
scale = 28000 / max(abs(s - dc) for s in signal)
with wave.open(str(Path(__file__).resolve().parents[1] / 'demo/audio/orbit.wav'), 'wb') as out:
    out.setparams((1, 2, rate, 0, 'NONE', 'not compressed'))
    out.writeframes(struct.pack(f'<{rate}h', *(round((s - dc) * scale) for s in signal)))
