#!/usr/bin/env python3
"""Synthesise the test songs for live map generation. Every sample is computed here (no samples,
no recordings), so the songs are free to ship. Needs numpy and oggenc.

    python3 tests/fixtures/songs/groove_132.py

groove_132.ogg (30 s) and groove_132_3min.ogg (180 s, lower bitrate). Beats fall at
FIRST_BEAT + k * 60 / BPM. Sections: 2 s pad intro, then every 32 s: 16 s groove, a 4 s quiet
breakdown (hats and pad only), 12 s groove; the last 2 s are a pad tail.
"""
import os
import subprocess
import wave

import numpy as np

BPM = 132.0
FIRST_BEAT = 2.0
RATE = 22050
CYCLE = 32.0                    # s between breakdowns
BREAKDOWN = (16.0, 20.0)        # s into each cycle: no kick, snare or bass
TAIL = 2.0
beat = 60.0 / BPM


def add(out, at, sound):
    n = len(out)
    i = int(round(at * RATE))
    j = min(n, i + len(sound))
    if 0 <= i < n:
        out[i:j] += sound[: j - i]


def kick(rng, vel):
    tt = np.arange(int(0.35 * RATE)) / RATE
    freq = 45.0 + 75.0 * np.exp(-tt * 28.0)
    return vel * np.sin(2 * np.pi * np.cumsum(freq) / RATE) * np.exp(-tt * 9.0)


def snare(rng, vel):
    tt = np.arange(int(0.25 * RATE)) / RATE
    noise = rng.uniform(-1, 1, len(tt))
    noise = noise - np.convolve(noise, np.ones(4) / 4, mode="same")      # crude high-pass
    tone = np.sin(2 * np.pi * 185.0 * tt)
    return vel * (0.7 * noise * np.exp(-tt * 18.0) + 0.4 * tone * np.exp(-tt * 25.0))


def hat(rng, vel):
    tt = np.arange(int(0.06 * RATE)) / RATE
    noise = rng.uniform(-1, 1, len(tt))
    noise = noise - np.convolve(noise, np.ones(2) / 2, mode="same")
    return vel * noise * np.exp(-tt * 70.0)


def bass(freq, dur, vel):
    tt = np.arange(int(dur * RATE)) / RATE
    saw = 2.0 * ((tt * freq) % 1.0) - 1.0
    saw = np.convolve(saw, np.ones(6) / 6, mode="same")                   # soften
    return vel * saw * np.minimum(1.0, tt * 200.0) * np.exp(-tt * 3.0)


def render(name, length, quality):
    rng = np.random.default_rng(132)
    n = int(length * RATE)
    t = np.arange(n) / RATE
    out = np.zeros(n)
    # pad: two detuned triangles, slow swell, the whole song
    pad = sum(np.abs(((t * f) % 1.0) * 2 - 1) * 2 - 1 for f in (110.0, 110.7, 164.8, 165.5))
    out += 0.05 * pad * (0.6 + 0.4 * np.sin(2 * np.pi * t / 8.0))
    notes = [55.0, 55.0, 65.41, 49.0]                                      # A1 A1 C2 G1, one per bar
    k = 0
    while FIRST_BEAT + k * beat < length - TAIL:
        at = FIRST_BEAT + k * beat
        quiet = BREAKDOWN[0] <= (at - FIRST_BEAT) % CYCLE < BREAKDOWN[1]
        if not quiet:
            add(out, at, kick(rng, 0.9))
            if k % 2 == 1:
                add(out, at, snare(rng, 0.55))
            add(out, at + beat / 2, bass(notes[(k // 4) % 4], beat / 2, 0.25))
            if k % 4 == 3:
                add(out, at + beat * 0.75, kick(rng, 0.5))                 # syncopated pickup
        add(out, at + beat / 2, hat(rng, 0.25 if quiet else 0.35))
        add(out, at, hat(rng, 0.15))
        k += 1
    out += rng.normal(0, 0.01, n)                                          # tape hiss
    out = np.tanh(out * 1.2) * 0.8
    here = os.path.dirname(os.path.abspath(__file__))
    wav = os.path.join(here, name + ".wav")
    with wave.open(wav, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes((out * 32767).astype(np.int16).tobytes())
    subprocess.run(["oggenc", "-Q", "-q", str(quality), "-o", os.path.join(here, name + ".ogg"), wav], check=True)
    os.remove(wav)
    print("%s.ogg: %d beats from %.1f s at %.0f BPM" % (name, k, FIRST_BEAT, BPM))


render("groove_132", 30.0, 2)
render("groove_132_3min", 180.0, -1)
