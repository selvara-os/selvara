#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Generates the Selvara sound set (ADR-0260): original sounds synthesised
from sine partials with soft attacks and exponential decays, warm and
quiet, nothing sampled or derived from other products. Writes 48 kHz
stereo WAV files; the package build encodes them to Ogg Vorbis.

Usage: make-sounds.py OUTDIR
"""
import sys
import wave
from pathlib import Path

import numpy as np

RATE = 48000


def tone(freq, dur, amp=0.5, decay=4.0, attack=0.008, partials=((1, 1.0), (2, 0.25), (3, 0.08)), detune=0.0):
    t = np.arange(int(RATE * dur)) / RATE
    sig = np.zeros_like(t)
    for mult, weight in partials:
        sig += weight * np.sin(2 * np.pi * freq * mult * (1 + detune) * t)
    env = np.minimum(1.0, t / attack) * np.exp(-decay * t)
    return amp * sig * env


def place(total, parts):
    """parts: list of (start_seconds, signal)."""
    out = np.zeros(int(RATE * total))
    for start, sig in parts:
        i = int(RATE * start)
        n = min(len(sig), len(out) - i)
        out[i:i + n] += sig[:n]
    return out


def stereo(sig, width=0.12):
    # A slight delay on the right channel gives a little space.
    d = int(RATE * 0.004 * width / 0.12)
    left = sig
    right = np.concatenate([np.zeros(d), sig[:-d]]) if d else sig
    return np.stack([left, right], axis=1)


def reverb(sig, decay=0.35, delays=(0.031, 0.047, 0.067, 0.089)):
    out = sig.copy()
    for k, dl in enumerate(delays):
        n = int(RATE * dl)
        tail = np.concatenate([np.zeros(n), sig[:-n]]) * (decay ** (k + 1))
        out += tail
    return out


def normalise(sig, peak=0.5):
    m = np.max(np.abs(sig)) or 1.0
    fade = np.ones(len(sig))
    f = int(RATE * 0.02)
    fade[-f:] = np.linspace(1, 0, f)
    return sig / m * peak * fade[:, None] if sig.ndim == 2 else sig / m * peak * fade


def write(path, sig):
    data = (np.clip(sig, -1, 1) * 32767).astype(np.int16)
    with wave.open(str(path), "wb") as w:
        w.setnchannels(2)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes(data.tobytes())


# Notes of a D major pentatonic set, the Selvara palette.
D4, FS4, A4, B4, D5, E5, FS5, A5, D6 = 293.66, 369.99, 440.0, 493.88, 587.33, 659.26, 739.99, 880.0, 1174.66

sounds = {}

# Startup: a rising, unhurried chord that blooms and fades (2.8 s).
bloom = place(3.0, [
    (0.00, tone(D4, 2.8, 0.35, 1.2, 0.05)),
    (0.12, tone(A4, 2.6, 0.30, 1.3, 0.05)),
    (0.24, tone(D5, 2.4, 0.28, 1.4, 0.05)),
    (0.36, tone(FS5, 2.2, 0.22, 1.6, 0.06)),
    (0.48, tone(A5, 2.0, 0.16, 1.9, 0.06, ((1, 1.0), (2, 0.1)))),
])
sounds["desktop-login"] = normalise(stereo(reverb(bloom, 0.4)), 0.45)

# Notification: two soft bell notes, a fifth apart.
sounds["message-new-instant"] = normalise(stereo(reverb(place(0.9, [
    (0.0, tone(A5, 0.7, 0.4, 6.0)), (0.11, tone(E5 * 2, 0.7, 0.3, 6.5))]))), 0.38)
sounds["dialog-information"] = sounds["message-new-instant"]
sounds["message"] = sounds["message-new-instant"]

# Error: a low, short double knock, never harsh.
sounds["dialog-error"] = normalise(stereo(reverb(place(0.5, [
    (0.0, tone(B4 / 2, 0.22, 0.5, 14.0, 0.004, ((1, 1.0), (2, 0.35), (3, 0.15)))),
    (0.13, tone(A4 / 2, 0.30, 0.5, 12.0, 0.004, ((1, 1.0), (2, 0.35), (3, 0.15))))]), 0.25)), 0.42)
sounds["dialog-warning"] = normalise(stereo(reverb(tone(FS4, 0.45, 0.5, 9.0, 0.004, ((1, 1.0), (2, 0.3))), 0.25)), 0.38)
sounds["bell"] = normalise(stereo(tone(D5, 0.35, 0.5, 10.0)), 0.3)

# Trash: a soft falling paper-like rustle made of filtered noise and a low note.
rng = np.random.default_rng(7)
n = int(RATE * 0.45)
noise = rng.standard_normal(n)
kernel = np.ones(24) / 24
noise = np.convolve(noise, kernel, mode="same") * np.exp(-9 * np.arange(n) / RATE)
trash = place(0.5, [(0.0, noise * 0.5), (0.05, tone(D4, 0.35, 0.25, 10.0))])
sounds["trash-empty"] = normalise(stereo(trash), 0.35)

# Screenshot: a crisp two-step shutter click.
click = lambda: np.concatenate([rng.standard_normal(int(RATE * 0.012)) * np.exp(-400 * np.arange(int(RATE * 0.012)) / RATE)])
sounds["screen-capture"] = normalise(stereo(place(0.25, [(0.0, click() * 0.8), (0.07, click() * 0.6), (0.0, tone(D6, 0.12, 0.08, 30.0))])), 0.4)
sounds["camera-shutter"] = sounds["screen-capture"]

# Charger: plugged rises, unplugged falls.
sounds["power-plug"] = normalise(stereo(reverb(place(0.6, [(0.0, tone(D5, 0.4, 0.4, 8.0)), (0.09, tone(A5, 0.45, 0.4, 7.0))]))), 0.36)
sounds["power-unplug"] = normalise(stereo(reverb(place(0.6, [(0.0, tone(A5, 0.4, 0.4, 8.0)), (0.09, tone(D5, 0.45, 0.4, 7.0))]))), 0.36)

# Devices, volume and completion.
sounds["device-added"] = normalise(stereo(place(0.4, [(0.0, tone(FS5, 0.3, 0.4, 10.0)), (0.07, tone(B4 * 2, 0.3, 0.35, 10.0))])), 0.3)
sounds["device-removed"] = normalise(stereo(place(0.4, [(0.0, tone(B4 * 2, 0.3, 0.4, 10.0)), (0.07, tone(FS5, 0.3, 0.35, 10.0))])), 0.3)
sounds["audio-volume-change"] = normalise(stereo(tone(A5, 0.12, 0.5, 30.0, 0.002)), 0.28)
sounds["complete"] = normalise(stereo(reverb(place(0.8, [(0.0, tone(D5, 0.5, 0.4, 7.0)), (0.1, tone(FS5, 0.5, 0.35, 7.0)), (0.2, tone(A5, 0.6, 0.3, 6.0))]))), 0.38)

out = Path(sys.argv[1])
out.mkdir(parents=True, exist_ok=True)
for name, sig in sounds.items():
    write(out / f"{name}.wav", sig)
print(len(sounds), "sounds")
