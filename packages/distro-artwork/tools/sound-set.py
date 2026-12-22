#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Synthesise the @DISTRO_NAME@ sound set and the welcome music.

Usage: sound-set.py OUTPUT_DIR

Every sound is generated here from code, so the set is original work with
nothing sampled or derived from another system's sounds (docs/brief.md 2.1).
The palette is wooden and soft, in keeping with the forest theme: struck
bars (a fundamental with the inharmonic partials of a tuned wooden bar),
breath-like filtered noise, and slow pads for the welcome music. Writes
16-bit WAV files at 48 kHz; the package converts them to Ogg Vorbis.

The set stays pending Davide's approval until he signs it off; until then
it is shown only in out/gallery.html.
"""

import math
import random
import struct
import sys
import wave
from pathlib import Path

RATE = 48000
# Partials of a tuned wooden bar (ratios to the fundamental) and their
# relative levels and decay speeds: the bright partials die first.
BAR = ((1.0, 1.0, 1.0), (3.93, 0.32, 2.6), (9.2, 0.08, 6.0))


def note(name):
    """Frequency of a note such as 'A4' or 'F#5'."""
    names = {"C": -9, "C#": -8, "D": -7, "D#": -6, "E": -5, "F": -4, "F#": -3,
             "G": -2, "G#": -1, "A": 0, "A#": 1, "B": 2}
    pitch, octave = name[:-1], int(name[-1])
    return 440.0 * 2 ** ((names[pitch] + 12 * (octave - 4)) / 12)


def silence(seconds):
    return [0.0] * int(RATE * seconds)


def mix(target, source, at=0.0, gain=1.0):
    start = int(RATE * at)
    if len(target) < start + len(source):
        target.extend([0.0] * (start + len(source) - len(target)))
    for i, value in enumerate(source):
        target[start + i] += value * gain
    return target


def struck(frequency, seconds, decay=4.0, brightness=1.0):
    """A soft mallet on a wooden bar."""
    out = []
    attack = int(RATE * 0.004)
    for i in range(int(RATE * seconds)):
        t = i / RATE
        value = 0.0
        for ratio, level, speed in BAR:
            value += level * (brightness if ratio > 1 else 1.0) * math.exp(-decay * speed * t) * math.sin(2 * math.pi * frequency * ratio * t)
        if i < attack:
            value *= i / attack
        out.append(value)
    return out


def breath(seconds, low, high, rise=0.02, decay=8.0, seed=1):
    """Filtered noise with a quick rise and an exponential fall."""
    rng = random.Random(seed)
    out = []
    a_low = math.exp(-2 * math.pi * low / RATE)
    a_high = math.exp(-2 * math.pi * high / RATE)
    lp = hp_in = hp = 0.0
    for i in range(int(RATE * seconds)):
        t = i / RATE
        x = rng.uniform(-1, 1)
        lp = (1 - a_high) * x + a_high * lp          # low-pass at `high`
        hp = a_low * (hp + lp - hp_in)               # high-pass at `low`
        hp_in = lp
        envelope = min(1.0, t / rise) * math.exp(-decay * max(0.0, t - rise))
        out.append(hp * envelope)
    return out


def pad(frequencies, seconds, attack=1.5, release=2.5):
    """A slow, slightly detuned chord for the music."""
    out = []
    total = int(RATE * seconds)
    for i in range(total):
        t = i / RATE
        envelope = min(1.0, t / attack) * min(1.0, (seconds - t) / release)
        value = 0.0
        for f in frequencies:
            for detune in (-0.35, 0.0, 0.35):
                value += math.sin(2 * math.pi * (f + detune) * t + 0.4 * math.sin(2 * math.pi * 0.21 * t))
        out.append(value * envelope / (3 * len(frequencies)))
    return out


def normalise(samples, peak=0.7):
    top = max(abs(s) for s in samples) or 1.0
    return [s * peak / top for s in samples]


def fade_tail(samples, seconds=0.05):
    n = int(RATE * seconds)
    for i in range(1, n + 1):
        samples[-i] *= i / n
    return samples


def write(path, left, right=None):
    right = right or left
    with wave.open(str(path), "wb") as w:
        w.setnchannels(2)
        w.setsampwidth(2)
        w.setframerate(RATE)
        frames = bytearray()
        for l_value, r_value in zip(left, right):
            frames += struct.pack("<hh", int(max(-1, min(1, l_value)) * 32767), int(max(-1, min(1, r_value)) * 32767))
        w.writeframes(bytes(frames))


def startup():
    """A warm chord that opens, with a rising wooden arpeggio over it."""
    out = silence(3.2)
    mix(out, pad([note("D3"), note("A3"), note("F#4")], 3.2, attack=0.6, release=1.6), gain=0.5)
    for k, name in enumerate(("D4", "A4", "D5", "F#5", "A5")):
        mix(out, struck(note(name), 2.2, decay=2.2), at=0.15 + 0.11 * k, gain=0.5 - 0.05 * k)
    return fade_tail(normalise(out, 0.6))


def notification():
    """Two soft notes, the second a fifth higher."""
    out = silence(0.9)
    mix(out, struck(note("E5"), 0.8, decay=5.0), at=0.0, gain=0.7)
    mix(out, struck(note("B5"), 0.8, decay=5.0), at=0.11, gain=0.6)
    return fade_tail(normalise(out, 0.5))


def error():
    """Two low, muted knocks."""
    out = silence(0.45)
    for at in (0.0, 0.14):
        mix(out, struck(note("A2"), 0.3, decay=14.0, brightness=0.5), at=at, gain=0.8)
        mix(out, breath(0.08, 200, 1200, rise=0.002, decay=60.0, seed=int(at * 100) + 3), at=at, gain=0.25)
    return fade_tail(normalise(out, 0.55))


def trash():
    """Simple and short: one soft brush of air and a light low tap."""
    out = silence(0.32)
    mix(out, breath(0.16, 700, 3500, rise=0.015, decay=22.0, seed=7), gain=0.45)
    mix(out, struck(note("D3"), 0.2, decay=16.0, brightness=0.35), at=0.09, gain=0.6)
    return fade_tail(normalise(out, 0.45), 0.04)


def screenshot():
    """A light double click, like a twig snapping softly."""
    out = silence(0.3)
    mix(out, breath(0.05, 1500, 9000, rise=0.001, decay=90.0, seed=11), gain=0.9)
    mix(out, breath(0.07, 1200, 7000, rise=0.001, decay=70.0, seed=12), at=0.07, gain=0.7)
    mix(out, struck(note("G6"), 0.2, decay=20.0, brightness=0.3), at=0.07, gain=0.15)
    return fade_tail(normalise(out, 0.5))


def charger():
    """Three rising notes: power comes in."""
    out = silence(0.9)
    for k, name in enumerate(("G4", "D5", "G5")):
        mix(out, struck(note(name), 0.7, decay=4.5), at=0.08 * k, gain=0.55)
    return fade_tail(normalise(out, 0.5))


def warm_pad(frequencies, seconds, attack=3.0, release=4.0):
    """A soft, low chord: sine voices with a little second harmonic, a
    slow swell and a long release, no vibrato."""
    out = []
    for i in range(int(RATE * seconds)):
        t = i / RATE
        envelope = min(1.0, t / attack) ** 2 * min(1.0, max(0.0, seconds - t) / release)
        value = 0.0
        for k, f in enumerate(frequencies):
            phase = 2 * math.pi * f * t + k
            value += math.sin(phase) + 0.12 * math.sin(2 * phase)
        out.append(value * envelope / len(frequencies))
    return out


def room(samples, mix_level=0.22):
    """A small room: four damped feedback delays in parallel (Schroeder),
    so the notes have some air around them."""
    delays = (1557, 1617, 1491, 1422)
    out = [0.0] * len(samples)
    for delay in delays:
        buffer = [0.0] * delay
        index = 0
        low = 0.0
        for i, x in enumerate(samples):
            y = buffer[index]
            low = 0.6 * y + 0.4 * low
            buffer[index] = x + 0.72 * low
            index = (index + 1) % delay
            out[i] += y / len(delays)
    return [x * (1 - mix_level) + w * mix_level for x, w in zip(samples, out)]


def welcome_music():
    """About thirty seconds, slow and calm, in stereo: four warm chords of
    eight seconds each in a low register, and a few unhurried wooden notes
    placed by hand, not on a grid, each a little softer or later than the
    last, with some room around them."""
    chords = (("D2", "A2", "F#3", "E4"), ("B1", "F#2", "D3", "A3"),
              ("G1", "D2", "B2", "F#3"), ("D2", "A2", "F#3", "A3"))
    length = 8.0
    total = length * len(chords) + 4
    left = silence(total)
    right = silence(total)
    for k, chord in enumerate(chords):
        voices = warm_pad([note(n) for n in chord], length + 3.0)
        mix(left, voices, at=k * length, gain=0.5)
        mix(right, voices, at=k * length + 0.015, gain=0.5)
    # (time, note, level, position from left 0 to right 1)
    phrase = ((2.4, "F#4", 0.30, 0.42), (5.9, "A4", 0.24, 0.55), (11.3, "D5", 0.26, 0.48),
              (14.6, "C#5", 0.18, 0.60), (19.1, "B4", 0.22, 0.40), (24.7, "A4", 0.20, 0.52),
              (27.9, "F#4", 0.16, 0.47))
    for at, name, level, pan in phrase:
        tone = struck(note(name), 4.0, decay=0.9, brightness=0.45)
        mix(left, tone, at=at, gain=level * (1 - pan) * 2)
        mix(right, tone, at=at, gain=level * pan * 2)
    left, right = room(left), room(right)
    top = max(max(abs(s) for s in left), max(abs(s) for s in right))
    left = [s * 0.55 / top for s in left]
    right = [s * 0.55 / top for s in right]
    fade_in = int(RATE * 2.5)
    for i in range(fade_in):
        left[i] *= i / fade_in
        right[i] *= i / fade_in
    return fade_tail(left, 5.0), fade_tail(right, 5.0)


def main(argv):
    if len(argv) != 2:
        sys.stderr.write(__doc__)
        return 2
    output = Path(argv[1])
    output.mkdir(parents=True, exist_ok=True)
    for name, make in (("startup", startup), ("notification", notification), ("error", error),
                       ("trash", trash), ("screenshot", screenshot), ("charger", charger)):
        write(output / f"{name}.wav", make())
    left, right = welcome_music()
    write(output / "welcome-music.wav", left, right)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
