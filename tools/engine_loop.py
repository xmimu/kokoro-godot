"""Render one second of stationary four-cylinder engine and road noise."""
import math
from pathlib import Path
import random
import struct
import wave

rate = 48000
rng = random.Random(312)
noise = [rng.uniform(-1, 1) for _ in range(rate)]
samples = []
for i in range(rate):
    # Four-stroke at 3000 rpm, two firing pulses per revolution.
    theta = math.tau * i / rate
    exhaust = sum(math.sin(100 * k * theta + 0.4 * k ** 2) / k ** 0.95 for k in range(1, 22))
    intake = 0.28 * math.sin(50 * theta) + 0.2 * math.sin(350 * theta)
    road = sum(noise[i - j] for j in range(15)) / 7
    samples.append((exhaust + intake) * (1 + 0.08 * math.sin(25 * theta)) + road)
gain = 28500 / max(map(abs, samples))
with wave.open(str(Path(__file__).resolve().parents[1] / 'demo/audio/engine.wav'), 'wb') as out:
    out.setparams((1, 2, rate, 0, 'NONE', 'not compressed'))
    out.writeframes(struct.pack(f'<{rate}h', *(round(s * gain) for s in samples)))
