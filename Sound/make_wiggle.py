#!/usr/bin/env python3
"""Makes Jokeren/wiggle.m4a, the sound of the hint wiggle.

Five short sliding hums, one for each swing of the cards (`Wiggle` in Hints.swift: five swings in 1.3 seconds).
The pitch curves follow a recording by Mathieu that shows how it should sound; the recording itself is not used.

Run on a Mac: python3 Sound/make_wiggle.py [output.m4a]
"""
import math
import os
import struct
import subprocess
import sys
import tempfile
import wave

RATE = 44100
SWING = 0.26  # seconds per swing
PEAK = 0.5

# Per hum: the pitch in Hz at evenly spaced moments, its length as a part of a swing, and its loudness.
HUMS = [
    ([145, 160, 205, 304, 333, 381, 436], 0.96, 1.00),
    ([200, 246, 261, 267, 259, 250, 330], 0.96, 0.85),
    ([239, 261, 287, 340, 403, 449, 500], 0.96, 0.80),
    ([126, 134, 142, 160, 185], 0.66, 0.75),
    ([215, 251, 239, 205, 217, 240, 253], 0.92, 0.75),
]

# Loudness of the overtones in dB. The recording is close to a pure tone; these are a little louder, because a phone
# speaker hardly plays the lowest tones.
OVERTONES = [0, -12, -24, -26, -28, -34, -38]
# The mouth-like ring of the recording: overtones near this pitch are louder.
RING, RING_WIDTH, RING_GAIN = 1300, 350, 10


def curve(points, x):
    """The value at x (0...1), smoothly between the points."""
    position = x * (len(points) - 1)
    i = min(int(position), len(points) - 2)
    t = position - i
    t = t * t * (3 - 2 * t)
    return points[i] + (points[i + 1] - points[i]) * t


def samples():
    # Room for the last hum to fade, still within the wiggle.
    out = [0.0] * int(RATE * SWING * len(HUMS))
    for n, (pitches, length, loudness) in enumerate(HUMS):
        start, count = int(n * SWING * RATE), int(length * SWING * RATE)
        phase = 0.0
        for i in range(count):
            x = i / count
            pitch = curve(pitches, x)
            phase += 2 * math.pi * pitch / RATE
            # Swells quickly, fades slowly, and is silent at both ends so nothing clicks.
            envelope = math.sin(math.pi * x ** 0.7) ** 1.2
            value = 0.0
            for h, level in enumerate(OVERTONES, start=1):
                ring = RING_GAIN * math.exp(-((h * pitch - RING) / RING_WIDTH) ** 2) if h > 1 else 0
                value += 10 ** ((level + ring) / 20) * math.sin(h * phase)
            out[start + i] += loudness * envelope * value
    top = max(map(abs, out))
    return [PEAK * v / top for v in out]


def main():
    here = os.path.dirname(os.path.abspath(__file__))
    target = sys.argv[1] if len(sys.argv) > 1 else os.path.join(here, "..", "Jokeren", "wiggle.m4a")
    data = samples()
    with tempfile.TemporaryDirectory() as folder:
        source = os.path.join(folder, "wiggle.wav")
        with wave.open(source, "wb") as file:
            file.setparams((1, 2, RATE, 0, "NONE", ""))
            file.writeframes(b"".join(struct.pack("<h", round(v * 32767)) for v in data))
        subprocess.run(["afconvert", "-f", "m4af", "-d", "aac", "-b", "96000", source, target], check=True)


if __name__ == "__main__":
    main()
