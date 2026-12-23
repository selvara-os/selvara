#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Generates the sound set of @DISTRO_NAME@ Canopy (ADR-0984).

Usage: canopy-sounds.py OUTDIR

Three sources: a wooden bar struck with a soft mallet, a felted string and
air moving through leaves, in a small warm room. The short sounds are one or
two strokes, never a tune. Nothing is sampled: every sound is computed here
with the standard library alone, then encoded to Ogg Vorbis with ffmpeg.
"""
import math
import random
import subprocess
import sys
import wave
from array import array
from multiprocessing import Pool
from pathlib import Path

RATE = 48000
TAU = 2 * math.pi


def note(name):
    steps = {"C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11}
    sharp = "#" in name
    return 440.0 * 2 ** ((steps[name[0]] + sharp + 12 * int(name[-1]) - 57) / 12)


def lowpass(signal, cutoff):
    k = 1 - math.exp(-TAU * cutoff / RATE)
    low, out = 0.0, []
    for x in signal:
        low += k * (x - low)
        out.append(low)
    return out


def highpass(signal, cutoff):
    return [x - low for x, low in zip(signal, lowpass(signal, cutoff))]


def strike(partials, seconds, attack):
    """Decaying partials (frequency, level, time to -60 dB), each kept up
    with a two-term recurrence, under one raised-cosine attack."""
    count = int(seconds * RATE)
    out = [0.0] * count
    for freq, level, t60 in partials:
        if freq > 12000 or level < 1e-5:
            continue
        step = math.exp(-6.9078 / (t60 * RATE))
        a, b = 2 * step * math.cos(TAU * freq / RATE), step * step
        phase = random.uniform(0, TAU)
        y1, y2 = level * math.sin(phase - TAU * freq / RATE), level * math.sin(phase - 2 * TAU * freq / RATE)
        for i in range(count):
            y = a * y1 - b * y2
            out[i] += y
            y2, y1 = y1, y
    rise = max(1, int(attack * RATE))
    for i in range(min(rise, count)):
        out[i] *= 0.5 - 0.5 * math.cos(math.pi * i / rise)
    fall = min(count, int(0.04 * RATE))
    for i in range(fall):
        out[count - 1 - i] *= 0.5 - 0.5 * math.cos(math.pi * i / fall)
    return out


def scale(signal, level):
    return [x * level for x in signal]


def mallet(length, cutoff, level):
    """The contact of a covered mallet: a very short, dull noise."""
    raw = [random.gauss(0, 1) * math.exp(-i / RATE / (length / 3)) for i in range(int(length * RATE))]
    return scale(lowpass(lowpass(raw, cutoff), cutoff), level)


def wood(name, level=1.0, ring=0.34, bright=0.5):
    """A wooden bar over a small resonator."""
    f = note(name)
    f *= 2 ** (random.uniform(-3, 3) / 1200)
    parts = [(f, 1.0, ring), (f * 1.003, 0.35, ring * 1.5), (f * 2.76, 0.20 * bright, ring * 0.32),
             (f * 5.4, 0.09 * bright, ring * 0.14), (f * 8.9, 0.03 * bright, ring * 0.07)]
    body = strike(parts, ring * 1.5, 0.0025)
    return scale(mix([(0, body), (0, mallet(0.012, 900 + 1400 * bright, 0.9))]), level)


def felt(name, seconds, level=1.0, soft=0.5):
    """A string struck through felt: three strings a hair apart, the upper
    partials muffled, a quick first decay and a long quiet one."""
    f0 = note(name)
    felt_edge = 900 - 500 * soft
    parts = []
    for k in range(1, 12):
        f = k * f0 * math.sqrt(1 + 0.0002 * k * k)
        amp = k ** -1.2 / (1 + (f / felt_edge) ** 2.4)
        t60 = 5.5 * (110 / f0) ** 0.4 / (1 + 0.35 * k)
        for cents, share in ((-0.7, 0.34), (0.1, 0.36), (0.8, 0.30)):
            parts.append((f * 2 ** (cents / 1200), amp * share * 0.7, t60 * 0.45))
            parts.append((f * 2 ** (cents / 1200), amp * share * 0.3, t60))
    body = strike(parts, seconds, 0.012 + 0.03 * soft)
    return scale(mix([(0, body), (0, mallet(0.03, 240, 0.7))]), level)


def leaves(seconds, peak_at, low, high, level):
    """Air through leaves: soft noise that swells once, with small gusts."""
    count = int(seconds * RATE)
    raw = highpass(lowpass(lowpass([random.gauss(0, 1) for _ in range(count)], high), high), low)
    gust, target, out = 0.8, 0.8, []
    for i, x in enumerate(raw):
        if i % 2400 == 0:
            target = random.uniform(0.55, 1.0)
        gust += (target - gust) * 0.0003
        t = i / count
        shape = math.sin(math.pi * t ** (math.log(0.5) / math.log(peak_at))) ** 2
        out.append(x * gust * shape * level)
    return out


def mix(parts):
    count = max(int(start * RATE) + len(signal) for start, signal in parts)
    out = [0.0] * count
    for start, signal in parts:
        at = int(start * RATE)
        for i, x in enumerate(signal):
            out[at + i] += x
    return out


def room(signal, wet, t60, dark):
    """Mono in, stereo out: eight damped delay lines that feed each other,
    odd ones heard on the left and even ones on the right."""
    tail = int(t60 * RATE)
    signal = signal + [0.0] * tail
    sizes = [int(RATE * s) for s in (0.0197, 0.0233, 0.0271, 0.0313, 0.0353, 0.0401, 0.0439, 0.0487)]
    gains = [10 ** (-3 * size / RATE / t60) for size in sizes]
    lines = [[0.0] * size for size in sizes]
    heads, lows = [0] * 8, [0.0] * 8
    k = 1 - math.exp(-TAU * dark / RATE)
    left, right = [], []
    for x in signal:
        heard = []
        for i in range(8):
            lows[i] += k * (lines[i][heads[i]] - lows[i])
            heard.append(lows[i])
        total = sum(heard) * 0.25
        for i in range(8):
            lines[i][heads[i]] = x * 0.35 + (heard[i] - total) * gains[i]
            heads[i] = (heads[i] + 1) % sizes[i]
        left.append(x * (1 - wet) + wet * (heard[0] + heard[2] - heard[4] + heard[6]))
        right.append(x * (1 - wet) + wet * (heard[1] - heard[3] + heard[5] + heard[7]))
    return left, right


def finish(sides, loudness, fade=0.08):
    """No rumble, one loudness (dBFS, over the loudest 50 ms), peaks under
    half of full scale, the silent end cut, a short fade."""
    sides = [highpass(side, 50) for side in sides]
    window = int(0.05 * RATE)
    power = [sum(l * l + r * r for l, r in zip(sides[0][i:i + window], sides[1][i:i + window])) / (2 * window)
             for i in range(0, max(1, len(sides[0]) - window), window)]
    gain = 10 ** (loudness / 20) / math.sqrt(max(power))
    peak = max(max(map(abs, side)) for side in sides) * gain
    if peak > 0.5:
        gain *= 0.5 / peak
    floor = 10 ** (-66 / 20) / gain
    end = max(i for i, (l, r) in enumerate(zip(*sides)) if abs(l) > floor or abs(r) > floor) + 1
    count = min(int(fade * RATE), end)
    out = []
    for side in sides:
        side = [x * gain for x in side[:end]]
        for i in range(count):
            side[end - 1 - i] *= (i / count) ** 2
        out.append(side)
    return out


def short(parts, wet=0.16, t60=0.45, loudness=-19.0):
    return finish(room(mix(parts), wet, t60, 2600), loudness)


def startup():
    """Two strokes, wood and string together, the second one higher and
    softer; the string rings on."""
    parts = [(0.00, felt("D3", 2.7, 0.70, 0.9)), (0.01, wood("A3", 0.34, 0.34, 0.15)),
             (0.38, felt("A3", 2.3, 0.42, 0.9)), (0.39, wood("D4", 0.28, 0.40, 0.15)), (0.42, felt("F#4", 2.2, 0.16, 1.0))]
    return finish(room(mix(parts), 0.34, 1.8, 1600), -17.0, 1.0)


def rustle(seconds, level):
    return leaves(seconds, 0.35, 700, 3200, level)


SOUNDS = {
    "desktop-login": startup,
    # Something plugged in goes up a fourth, something taken out comes down.
    "device-added": lambda: short([(0, wood("A4", 0.8, 0.16)), (0.075, wood("D5", 0.9, 0.24))]),
    "device-removed": lambda: short([(0, wood("D5", 0.7, 0.14)), (0.075, wood("A4", 0.9, 0.22))]),
    "power-plug": lambda: short([(0, wood("D4", 0.6, 0.3, 0.3)), (0.01, felt("A4", 0.6, 0.6, 0.6))], 0.2, 0.6),
    "power-unplug": lambda: short([(0, wood("D4", 0.9, 0.24, 0.2))], 0.16, 0.45, -21),
    "message-new-instant": lambda: short([(0, wood("E4", 0.8, 0.3, 0.4)), (0.0, felt("B4", 0.6, 0.35, 0.6))], 0.2, 0.6),
    "dialog-information": lambda: short([(0, wood("E4", 0.8, 0.3, 0.35))]),
    "dialog-warning": lambda: short([(0, wood("G3", 0.9, 0.34, 0.4))]),
    "dialog-error": lambda: short([(0, wood("E3", 0.9, 0.16, 0.5)), (0.12, wood("E3", 0.75, 0.2, 0.4))]),
    "trash-empty": lambda: short([(0, rustle(0.32, 1.6)), (0.23, wood("G3", 0.5, 0.14, 0.4))], 0.12, 0.35),
    "screen-capture": lambda: short([(0, mallet(0.016, 2600, 2.4)), (0.055, mallet(0.02, 1700, 2.0)),
                                     (0.055, wood("A4", 0.16, 0.08, 0.4))], 0.08, 0.25),
    "audio-volume-change": lambda: short([(0, wood("A4", 0.8, 0.06, 0.4))], 0.05, 0.2, -23),
    "complete": lambda: short([(0, wood("D4", 0.7, 0.26, 0.4)), (0.11, wood("A4", 0.7, 0.34, 0.4)), (0.11, felt("D4", 0.7, 0.3, 0.7))], 0.2, 0.6),
    "battery-low": lambda: short([(0, wood("A3", 0.9, 0.24, 0.3)), (0.2, wood("F#3", 0.9, 0.3, 0.3))], 0.18, 0.5),
    "bell": lambda: short([(0, wood("D4", 0.8, 0.18, 0.4))], 0.1, 0.3),
}


def render(job):
    name, outdir = job
    # The seed the start-up sound had when Davide chose it by ear.
    random.seed("startup-2" if name == "desktop-login" else name)
    left, right = SOUNDS[name]()
    data = array("h", (int(max(-1, min(1, x)) * 32767) for pair in zip(left, right) for x in pair))
    path = Path(outdir) / f"{name}.wav"
    with wave.open(str(path), "wb") as out:
        out.setnchannels(2)
        out.setsampwidth(2)
        out.setframerate(RATE)
        out.writeframes(data.tobytes())
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", str(path), "-c:a", "libvorbis", "-q:a", "6",
                    str(path.with_suffix(".oga"))], check=True)
    return f"{name}: {len(left) / RATE:.2f} s, peak {20 * math.log10(max(max(map(abs, left)), max(map(abs, right)))):.1f} dBFS"


if __name__ == "__main__":
    Path(sys.argv[1]).mkdir(parents=True, exist_ok=True)
    with Pool(4) as pool:
        for line in pool.imap(render, [(name, sys.argv[1]) for name in SOUNDS]):
            print(line)
