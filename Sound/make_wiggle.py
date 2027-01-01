#!/usr/bin/env python3
"""Makes Jokeren/wiggle.m4a, the sound of the hint wiggle.

A little bell with five quick taps, after which the last one dies away. It starts together with the wiggle
(`Wiggle` in Hints.swift) and is over sooner.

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
GAP = 0.09  # seconds between two taps
LENGTH = 1.06  # seconds, with the last tap dying away
FADE = 0.25  # seconds at the end, so that nothing clicks
PEAK = 0.4
PITCH = 2093  # Hz

# The clapper hits one side and then the other: per tap the pitch as a ratio, and how long it rings on.
# Only the last tap rings on for longer, so that the others stay apart.
TAPS = [(1.0, 0.6), (1.06, 0.6), (1.0, 0.6), (1.06, 0.6), (1.0, 0.8)]

# The tones of a small bell: pitch as a ratio, loudness, and the time in seconds in which it fades to a third.
# Two tones close together make it shimmer.
TONES = [(1.0, 1.0, 0.28), (1.004, 0.5, 0.26), (2.0, 0.25, 0.16), (2.76, 0.45, 0.11), (5.40, 0.18, 0.04)]
ATTACK = 0.002


def samples():
    count = int(RATE * LENGTH)
    out = [0.0] * count
    for n, (ratio, ring) in enumerate(TAPS):
        start = int(n * GAP * RATE)
        for i in range(count - start):
            t = i / RATE
            value = sum(level * math.exp(-t / (decay * ring)) * math.sin(2 * math.pi * PITCH * ratio * tone * t)
                        for tone, level, decay in TONES)
            out[start + i] += min(1, t / ATTACK) * value
    fade = int(FADE * RATE)
    for i in range(fade):
        out[count - 1 - i] *= i / fade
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
