#!/usr/bin/env python3
"""Synthesise groove_132.ogg, the test song for live map generation. Every sample is computed
here (no samples, no recordings), so the song is free to ship. Needs numpy and oggenc.

    python3 tests/fixtures/songs/groove_132.py

Beats fall at FIRST_BEAT + k * 60 / BPM. Sections: 2 s pad intro, groove, a quiet breakdown
(hats and pad only), groove again, then a pad tail.
"""
import os
import subprocess
import wave

import numpy as np

BPM = 132.0
FIRST_BEAT = 2.0
RATE = 22050
LENGTH = 30.0
BREAKDOWN = (18.0, 22.0)        # seconds: no kick, snare or bass
GROOVE_END = 28.0

rng = np.random.default_rng(132)
n = int(LENGTH * RATE)
t = np.arange(n) / RATE
out = np.zeros(n)
beat = 60.0 / BPM


def add(at, sound):
    i = int(round(at * RATE))
    j = min(n, i + len(sound))
    if 0 <= i < n:
        out[i:j] += sound[: j - i]


def kick(vel):
    tt = np.arange(int(0.35 * RATE)) / RATE
    freq = 45.0 + 75.0 * np.exp(-tt * 28.0)
    return vel * np.sin(2 * np.pi * np.cumsum(freq) / RATE) * np.exp(-tt * 9.0)


def snare(vel):
    tt = np.arange(int(0.25 * RATE)) / RATE
    noise = rng.uniform(-1, 1, len(tt))
    noise = noise - np.convolve(noise, np.ones(4) / 4, mode="same")      # crude high-pass
    tone = np.sin(2 * np.pi * 185.0 * tt)
    return vel * (0.7 * noise * np.exp(-tt * 18.0) + 0.4 * tone * np.exp(-tt * 25.0))


def hat(vel):
    tt = np.arange(int(0.06 * RATE)) / RATE
    noise = rng.uniform(-1, 1, len(tt))
    noise = noise - np.convolve(noise, np.ones(2) / 2, mode="same")
    return vel * noise * np.exp(-tt * 70.0)


def bass(freq, dur, vel):
    tt = np.arange(int(dur * RATE)) / RATE
    saw = 2.0 * ((tt * freq) % 1.0) - 1.0
    saw = np.convolve(saw, np.ones(6) / 6, mode="same")                   # soften
    return vel * saw * np.minimum(1.0, tt * 200.0) * np.exp(-tt * 3.0)


# pad: two detuned triangles, slow swell, the whole song
pad = sum(np.abs(((t * f) % 1.0) * 2 - 1) * 2 - 1 for f in (110.0, 110.7, 164.8, 165.5))
out += 0.05 * pad * (0.6 + 0.4 * np.sin(2 * np.pi * t / 8.0))

notes = [55.0, 55.0, 65.41, 49.0]                                          # A1 A1 C2 G1, one per bar
k = 0
while FIRST_BEAT + k * beat < GROOVE_END:
    at = FIRST_BEAT + k * beat
    quiet = BREAKDOWN[0] <= at < BREAKDOWN[1]
    if not quiet:
        add(at, kick(0.9))
        if k % 2 == 1:
            add(at, snare(0.55))
        add(at + beat / 2, bass(notes[(k // 4) % 4], beat / 2, 0.25))
        if k % 4 == 3:
            add(at + beat * 0.75, kick(0.5))                               # syncopated pickup
    add(at + beat / 2, hat(0.25 if quiet else 0.35))
    add(at, hat(0.15))
    k += 1

out += rng.normal(0, 0.01, n)                                              # tape hiss
out = np.tanh(out * 1.2) * 0.8
here = os.path.dirname(os.path.abspath(__file__))
wav = os.path.join(here, "groove_132.wav")
with wave.open(wav, "wb") as w:
    w.setnchannels(1)
    w.setsampwidth(2)
    w.setframerate(RATE)
    w.writeframes((out * 32767).astype(np.int16).tobytes())
subprocess.run(["oggenc", "-Q", "-q", "2", "-o", os.path.join(here, "groove_132.ogg"), wav], check=True)
os.remove(wav)
print("groove_132.ogg: %d beats from %.1f s at %.0f BPM" % (k, FIRST_BEAT, BPM))
