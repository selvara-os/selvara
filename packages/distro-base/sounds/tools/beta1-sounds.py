#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Generates the Beta 1 sound set of @DISTRO_NAME@ (docs/beta1-spec.md 12).

Usage: beta1-sounds.py OUTDIR

Calm, warm, low-mid sounds with soft attacks and natural decays, from
three modelled instruments: a felt piano (stiff-string partials, a felt
hammer that softens the upper partials, three detuned strings, a two-stage
decay), a soft mallet on a wooden bar (the bar's inharmonic modes) and a
struck glass (the modes of a glass bowl). A convolution reverb made from
decaying noise, darker as it fades, gives them a room. Nothing is sampled:
every sound is computed here, so the set is original work.

Each sound comes in two variants, a and b, written as 48 kHz stereo WAV
and Ogg Vorbis files, with an index.html to listen to them side by side.
Nothing ships until Davide approves each sound by ear; until then the
system plays no event sounds (ADR-0350).
"""

import html
import subprocess
import sys
import wave
from pathlib import Path

import numpy as np

RATE = 48000
RNG = np.random.default_rng(14112026)

# Equal temperament, A4 = 440 Hz.
NOTES = {name: 440.0 * 2 ** ((index - 57) / 12)
         for index, name in ((octave * 12 + step, f"{letter}{octave}")
                             for octave in range(0, 8)
                             for step, letter in enumerate(
                                 ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]))}


def n(name):
    return NOTES[name]


def times(count):
    return np.arange(count) / RATE


def samples(seconds):
    return int(round(seconds * RATE))


# Filters in the frequency domain: zero phase, any order, fast on long
# signals.
def spectral(signal, response):
    size = 1 << int(np.ceil(np.log2(len(signal) * 2)))
    spectrum = np.fft.rfft(signal, size)
    freqs = np.fft.rfftfreq(size, 1 / RATE)
    return np.fft.irfft(spectrum * response(freqs), size)[:len(signal)]


def lowpass(signal, cutoff, order=2):
    return spectral(signal, lambda f: 1 / np.sqrt(1 + (f / cutoff) ** (2 * order)))


def highpass(signal, cutoff, order=2):
    return spectral(signal, lambda f: 1 / np.sqrt(1 + (np.maximum(f, 1e-6) / cutoff) ** (-2 * order)))


def bandpass(signal, low, high, order=2):
    return highpass(lowpass(signal, high, order), low, order)


def soft_attack(count, attack):
    """A raised-cosine rise over attack seconds."""
    rise = np.clip(times(count) / max(attack, 1e-4), 0, 1)
    return 0.5 - 0.5 * np.cos(np.pi * rise)


def ending(count, seconds=0.06):
    """A note cut where it is computed would click: it fades out over its
    last moments instead."""
    env = np.ones(count)
    f = min(samples(seconds), count)
    env[count - f:] = (0.5 + 0.5 * np.cos(np.linspace(0, np.pi, f)))
    return env


def damper(count, at, t60=0.12):
    """After `at` seconds the sound dies within t60 (a damped note)."""
    t = times(count)
    env = np.ones(count)
    after = t > at
    env[after] = np.exp(-6.9078 * (t[after] - at) / t60)
    return env


def modes(f0, ratios, levels, t60s, seconds, attack, detune_cents=0.0):
    """A sum of decaying sine modes, each with its own decay time."""
    count = samples(seconds)
    t = times(count)
    out = np.zeros(count)
    for ratio, level, t60 in zip(ratios, levels, t60s):
        freq = f0 * ratio
        if freq > RATE * 0.42:
            continue
        env = np.exp(-6.9078 * t / t60)
        voices = (0.0,) if not detune_cents else (-detune_cents, detune_cents)
        for cents in voices:
            f = freq * 2 ** (cents / 1200)
            out += level / len(voices) * np.sin(2 * np.pi * f * t + RNG.uniform(0, 2 * np.pi)) * env
    return out * soft_attack(count, attack) * ending(count)


def felt_piano(name, seconds, velocity=0.6, damp_at=None):
    """A felt piano note: stiff-string partials, three strings slightly out
    of tune with each other, a soft felt hammer, prompt and after sound."""
    f0 = n(name)
    count = samples(seconds)
    t = times(count)
    stiffness = 0.00018 * (f0 / 130.0) ** 1.2
    # The felt hammer: a soft strike reaches fewer partials.
    felt = 380 + 900 * velocity
    sustain = 7.5 * (110.0 / f0) ** 0.45
    out = np.zeros(count)
    for k in range(1, 28):
        freq = k * f0 * np.sqrt(1 + stiffness * k * k)
        if freq > 9000:
            break
        level = (1 / k ** 1.15) / (1 + (freq / felt) ** 3)
        if level < 2e-4:
            continue
        tau1 = sustain / (1 + 0.32 * k) / 6.9078 * 0.55
        tau2 = tau1 * 3.4
        env = 0.72 * np.exp(-t / tau1) + 0.28 * np.exp(-t / tau2)
        for cents in (-0.55, 0.0, 0.6):
            f = freq * 2 ** (cents / 1200)
            out += level / 3 * np.sin(2 * np.pi * f * t + RNG.uniform(0, 2 * np.pi)) * env
    # The thump of the felt, very low and short.
    thump = lowpass(RNG.standard_normal(count), 260, 2) * np.exp(-t / 0.012) * 0.05
    out = (out + thump) * soft_attack(count, 0.004 + 0.01 * (1 - velocity))
    if damp_at is not None:
        out *= damper(count, damp_at)
    return out * ending(count) * velocity


def wood(name, seconds, velocity=0.6, softness=0.7):
    """A soft mallet on a tuned wooden bar with its resonator."""
    f0 = n(name)
    bar = modes(f0, (1.0, 3.93, 9.2, 15.4), (1.0, 0.22 * (1 - softness * 0.6), 0.05, 0.015),
                (0.75 * (220 / f0) ** 0.3, 0.22, 0.07, 0.035), seconds, 0.004 + 0.004 * softness)
    tube = modes(f0, (1.0,), (0.35,), (1.1 * (220 / f0) ** 0.3,), seconds, 0.012)
    return lowpass(bar + tube, 2600 - 1400 * softness, 2) * velocity


def glass(name, seconds, velocity=0.6):
    """A glass bowl struck softly: its inharmonic modes, the upper ones
    shorter, each pair a little apart so it shimmers."""
    f0 = n(name)
    return modes(f0, (1.0, 2.32, 4.25, 6.63, 9.38), (1.0, 0.42, 0.16, 0.06, 0.02),
                 (2.6, 1.5, 0.8, 0.45, 0.25), seconds, 0.006, detune_cents=1.6) * velocity


def pad(names, seconds, attack, release, brightness=1400.0, motion=0.22):
    """A slow pad: every note a few detuned voices of soft harmonics,
    each harmonic breathing on its own slow cycle."""
    count = samples(seconds)
    t = times(count)
    out = np.zeros(count)
    for name in names:
        f0 = n(name)
        for k in range(1, 9):
            level = 1 / k ** 2
            lfo = 1 + motion * np.sin(2 * np.pi * RNG.uniform(0.03, 0.12) * t + RNG.uniform(0, 2 * np.pi))
            for cents in (-5.0, 0.0, 4.0):
                f = f0 * k * 2 ** (cents / 1200)
                out += level * lfo * np.sin(2 * np.pi * f * t + RNG.uniform(0, 2 * np.pi))
    out = lowpass(out, brightness, 2)
    env = soft_attack(count, attack)
    fall = np.clip((seconds - t) / release, 0, 1)
    return out * env * (0.5 - 0.5 * np.cos(np.pi * fall))


def breath(seconds, low=300.0, high=1600.0, level=0.03):
    count = samples(seconds)
    return bandpass(RNG.standard_normal(count), low, high, 2) * level * ending(count, 1.0)


def room(seconds=2.4, t60=1.7, darkness=1500.0, seed=0):
    """A stereo impulse response: decorrelated noise for each side, bright
    early and dark late, after a short pre-delay."""
    rng = np.random.default_rng(seed + 99)
    count = samples(seconds)
    t = times(count)
    sides = []
    for _ in range(2):
        noise = rng.standard_normal(count)
        dark = lowpass(noise, darkness, 1)
        bright = lowpass(noise, darkness * 4, 1)
        mix = np.exp(-t / (t60 * 0.18))
        ir = (mix * bright + (1 - mix) * dark) * np.exp(-6.9078 * t / t60)
        ir = np.concatenate([np.zeros(samples(0.014)), ir])
        sides.append(ir / np.sqrt(np.sum(ir ** 2)))
    return sides


def reverb(signal, wet=0.22, t60=1.7, darkness=1500.0):
    """Mono in, stereo out: the dry sound in the middle, the room around."""
    left_ir, right_ir = room(max(1.0, t60 * 1.5), t60, darkness)
    tail = samples(t60 * 1.2)
    padded = np.concatenate([signal, np.zeros(tail)])
    size = 1 << int(np.ceil(np.log2(len(padded) + len(left_ir))))
    spectrum = np.fft.rfft(padded, size)
    left = np.fft.irfft(spectrum * np.fft.rfft(left_ir, size), size)[:len(padded)]
    right = np.fft.irfft(spectrum * np.fft.rfft(right_ir, size), size)[:len(padded)]
    dry = padded * (1 - wet)
    return np.stack([dry + wet * left, dry + wet * right], axis=1)


def place(seconds, parts):
    """parts: (start, mono signal) pairs on one track."""
    out = np.zeros(samples(seconds))
    for start, signal in parts:
        i = samples(start)
        count = min(len(signal), len(out) - i)
        out[i:i + count] += signal[:count]
    return out


def master(stereo, loudness_db, peak=0.5, fade_out=0.04):
    """Rumble filtered, set to a loudness (RMS over the part that sounds,
    in dBFS), the peaks held under `peak`, a short fade at the end."""
    stereo = np.stack([highpass(stereo[:, 0], 45, 2), highpass(stereo[:, 1], 45, 2)], axis=1)
    mono = np.mean(stereo, axis=1)
    level = np.abs(mono)
    active = mono[level > np.max(level) * 0.05]
    rms = np.sqrt(np.mean(active ** 2)) if len(active) else 1.0
    stereo = stereo * (10 ** (loudness_db / 20) / rms)
    top = np.max(np.abs(stereo))
    if top > peak:
        stereo *= peak / top
    count = len(stereo)
    fade = np.ones(count)
    f = min(samples(fade_out), count)
    fade[count - f:] = np.linspace(1, 0, f) ** 2
    rise = min(samples(0.002), count)
    fade[:rise] *= np.linspace(0, 1, rise)
    return stereo * fade[:, None]


def trim(stereo, floor_db=-70):
    """Drops the silent end."""
    level = np.max(np.abs(stereo), axis=1)
    loud = np.nonzero(level > 10 ** (floor_db / 20))[0]
    end = loud[-1] + samples(0.02) if len(loud) else len(stereo)
    return stereo[:min(end, len(stereo))]


# Loudness of each family, in dBFS RMS: quiet, the startup a little more
# present, the music the quietest.
UI = -31.0
STARTUP = -27.0
MUSIC = -33.0


def ui(signal, wet=0.18, t60=1.1):
    return master(trim(reverb(signal, wet, t60)), UI)


def build():
    sounds = {}

    # Startup: one warm chord that swells and settles (2 s). a: felt
    # piano over a pad, D with the ninth and the major seventh, no third;
    # b: a glass and pad chord on G, the same colour.
    def startup(signal):
        # 2 s in all: the room's tail fades with the chord.
        stereo = reverb(signal, 0.3, 1.3)[:samples(2.0)]
        fall = np.clip((2.0 - times(len(stereo))) / 0.9, 0, 1) ** 1.5
        return master(stereo * fall[:, None], STARTUP)
    chord_a = ["D2", "A2", "E3", "A3", "C#4"]
    swell = pad(chord_a, 2.0, 0.5, 1.0, 1100, 0.12) * 0.05
    struck = sum(felt_piano(name, 1.7, 0.42 + 0.04 * i) for i, name in enumerate(chord_a))
    sounds["desktop-login", "a"] = startup(place(2.0, [(0.0, swell), (0.3, struck)]))
    chord_b = ["G2", "D3", "A3", "B3", "F#4"]
    swell = pad(chord_b, 2.0, 0.55, 1.0, 1300, 0.12) * 0.05
    struck = sum(glass(name, 1.65, 0.25) for name in chord_b[2:]) + wood("G2", 1.65, 0.5, 0.9)
    sounds["desktop-login", "b"] = startup(place(2.0, [(0.0, swell), (0.34, struck)]))

    # Notification: one soft struck note with a little air. a: wood with a
    # glass overtone; b: a felt piano fifth, struck together.
    sounds["message-new-instant", "a"] = ui(place(0.9, [(0.0, wood("A3", 0.8, 0.7)), (0.0, glass("E4", 0.8, 0.07))]))
    sounds["message-new-instant", "b"] = ui(felt_piano("D4", 1.0, 0.5, 0.75) + felt_piano("A4", 1.0, 0.4, 0.75))

    # Information: the notification's quieter cousin, a single glass tone.
    sounds["dialog-information", "a"] = ui(glass("A4", 1.0, 0.5))
    sounds["dialog-information", "b"] = ui(felt_piano("A3", 0.9, 0.5, 0.6))

    # Error: two muted low knocks, never harsh.
    knock_a = wood("E3", 0.3, 0.8, 0.9)
    sounds["dialog-error", "a"] = ui(place(0.5, [(0.0, knock_a), (0.13, knock_a * 0.8)]), 0.12, 0.8)
    sounds["dialog-error", "b"] = ui(place(0.6, [(0.0, felt_piano("D3", 0.5, 0.6, 0.12) + felt_piano("E3", 0.5, 0.45, 0.12)),
                                                 (0.15, felt_piano("D3", 0.5, 0.45, 0.12))]), 0.12, 0.8)

    # Warning: one low note, a little longer.
    sounds["dialog-warning", "a"] = ui(wood("D3", 0.7, 0.8, 0.8), 0.16, 1.0)
    sounds["dialog-warning", "b"] = ui(felt_piano("D3", 0.9, 0.55, 0.45), 0.16, 1.0)

    # Trash: air through paper and a soft wooden drop.
    swish_t = times(samples(0.45))
    swish = bandpass(RNG.standard_normal(len(swish_t)), 300, 1400, 2) * np.sin(np.pi * np.clip(swish_t / 0.45, 0, 1)) ** 2 * 0.06
    sounds["trash-empty", "a"] = ui(place(0.7, [(0.0, swish), (0.3, wood("A2", 0.4, 0.6, 1.0))]), 0.14, 0.9)
    sounds["trash-empty", "b"] = ui(place(0.7, [(0.0, swish * 0.8), (0.22, wood("E3", 0.3, 0.5, 1.0)), (0.32, wood("A2", 0.35, 0.45, 1.0))]), 0.14, 0.9)

    # Screenshot: a soft, felt-covered shutter, two steps.
    def shutter(length=0.018):
        count = samples(length)
        return lowpass(RNG.standard_normal(count), 1100, 2) * np.exp(-times(count) / 0.004) * 0.35
    sounds["screen-capture", "a"] = ui(place(0.3, [(0.0, shutter()), (0.075, shutter() * 0.7), (0.0, wood("A4", 0.15, 0.15, 1.0))]), 0.1, 0.5)
    sounds["screen-capture", "b"] = ui(place(0.4, [(0.0, shutter() * 0.8), (0.05, glass("E4", 0.35, 0.1))]), 0.12, 0.6)

    # Charger: plugged rises a fifth, unplugged falls; device added and
    # removed the same in wood.
    sounds["power-plug", "a"] = ui(place(0.8, [(0.0, glass("D4", 0.7, 0.35)), (0.09, glass("A4", 0.7, 0.3))]))
    sounds["power-plug", "b"] = ui(place(0.8, [(0.0, felt_piano("D4", 0.7, 0.45, 0.5)), (0.09, felt_piano("A4", 0.7, 0.4, 0.5))]))
    sounds["power-unplug", "a"] = ui(place(0.8, [(0.0, glass("A4", 0.7, 0.3)), (0.09, glass("D4", 0.7, 0.35))]))
    sounds["power-unplug", "b"] = ui(place(0.8, [(0.0, felt_piano("A4", 0.7, 0.4, 0.5)), (0.09, felt_piano("D4", 0.7, 0.45, 0.5))]))
    sounds["device-added", "a"] = ui(place(0.6, [(0.0, wood("D4", 0.5, 0.6)), (0.08, wood("A4", 0.5, 0.5))]))
    sounds["device-added", "b"] = ui(place(0.6, [(0.0, wood("A3", 0.5, 0.6)), (0.08, wood("E4", 0.5, 0.5))]))
    sounds["device-removed", "a"] = ui(place(0.6, [(0.0, wood("A4", 0.5, 0.5)), (0.08, wood("D4", 0.5, 0.6))]))
    sounds["device-removed", "b"] = ui(place(0.6, [(0.0, wood("E4", 0.5, 0.5)), (0.08, wood("A3", 0.5, 0.6))]))

    # Volume: the shortest tick there is.
    sounds["audio-volume-change", "a"] = ui(wood("A4", 0.12, 0.6, 0.8), 0.06, 0.4)
    sounds["audio-volume-change", "b"] = ui(glass("A4", 0.15, 0.3), 0.06, 0.4)

    # Low battery: a low glass tone twice; charging complete: a calm dyad.
    sounds["battery-low", "a"] = ui(place(0.9, [(0.0, glass("E3", 0.5, 0.5)), (0.22, glass("E3", 0.6, 0.4))]))
    sounds["battery-low", "b"] = ui(place(0.9, [(0.0, wood("E3", 0.4, 0.7)), (0.2, wood("E3", 0.5, 0.55))]))
    sounds["complete", "a"] = ui(felt_piano("A3", 1.0, 0.5, 0.8) + felt_piano("E4", 1.0, 0.4, 0.8))
    sounds["complete", "b"] = ui(glass("A3", 1.0, 0.4) + glass("E4", 1.0, 0.25))
    sounds["bell", "a"] = ui(glass("D4", 0.8, 0.4))
    sounds["bell", "b"] = ui(wood("D4", 0.5, 0.6))

    # Welcome music: 64 s that loop, a slow bed of two voicings breathing
    # into each other, no melody. b adds a felt piano chord now and then,
    # very soft.
    length = 64.0
    first = pad(["D2", "A2", "E3", "A3"], length, 6.0, 6.0, 1200, 0.3)
    second = pad(["B1", "F#2", "D3", "A3"], length, 6.0, 6.0, 1100, 0.3)
    t = times(len(first))
    blend = 0.5 - 0.5 * np.cos(2 * np.pi * t / length)
    bed = first * (1 - blend) + second * blend + breath(length, 250, 1200, 0.004)
    music_a = reverb(bed * 0.05, 0.45, 3.2, 1100)
    strikes = place(length, [(start, sum(felt_piano(name, 6.0, 0.25) for name in chord))
                             for start, chord in ((4.0, ["D3", "A3", "E4"]), (20.0, ["B2", "F#3", "D4"]),
                                                  (36.0, ["D3", "A3", "E4"]), (52.0, ["B2", "F#3", "C#4"]))])
    music_b = reverb(bed * 0.05 + strikes * 0.35, 0.45, 3.2, 1100)
    for variant, music in (("a", music_a), ("b", music_b)):
        # The tail wraps round to the start, so the loop has no seam.
        loop = music[:samples(length)].copy()
        tail = music[samples(length):]
        loop[:len(tail)] += tail
        sounds["welcome-music", variant] = master(loop, MUSIC, 0.4, fade_out=0.0)
    return sounds


DESCRIPTIONS = {
    "desktop-login": "Startup: one warm chord that swells and settles.",
    "message-new-instant": "Notification (also message).",
    "dialog-information": "Information.",
    "dialog-error": "Error.",
    "dialog-warning": "Warning.",
    "trash-empty": "Emptying the Trash.",
    "screen-capture": "Screenshot (also camera-shutter).",
    "power-plug": "Charger connected.",
    "power-unplug": "Charger disconnected.",
    "device-added": "A device connected.",
    "device-removed": "A device removed.",
    "audio-volume-change": "Volume feedback.",
    "battery-low": "Low battery.",
    "complete": "Done (charging complete, a task finished).",
    "bell": "Bell.",
    "welcome-music": "Welcome music: a 64 s loop, no melody.",
}


def write_wav(path, stereo):
    data = (np.clip(stereo, -1, 1) * 32767).astype("<i2")
    with wave.open(str(path), "wb") as out:
        out.setnchannels(2)
        out.setsampwidth(2)
        out.setframerate(RATE)
        out.writeframes(data.tobytes())


def main():
    outdir = Path(sys.argv[1])
    outdir.mkdir(parents=True, exist_ok=True)
    sounds = build()
    rows = []
    for (name, variant), stereo in sorted(sounds.items()):
        wav = outdir / f"{name}-{variant}.wav"
        write_wav(wav, stereo)
        subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", str(wav), "-c:a", "libvorbis", "-q:a", "6",
                        str(outdir / f"{name}-{variant}.oga")], check=True)
        print(f"{name}-{variant}: {len(stereo) / RATE:.2f} s, peak {20 * np.log10(np.max(np.abs(stereo))):.1f} dBFS")
    for name in DESCRIPTIONS:
        cells = "".join(f'<td><audio controls preload="none" src="{name}-{v}.oga"></audio><br>{v}</td>' for v in "ab")
        rows.append(f"<tr><th>{html.escape(name)}</th><td>{html.escape(DESCRIPTIONS[name])}</td>{cells}</tr>")
    (outdir / "index.html").write_text(
        "<!doctype html><meta charset=utf-8><title>Sounds for Beta 1</title>"
        "<style>body{font:15px system-ui;background:#111;color:#eee;margin:32px}"
        "td,th{padding:8px 12px;text-align:left;border-bottom:1px solid #333}"
        "p{color:#ffb340}</style><h1>Sounds for Beta 1</h1>"
        "<p>Pending Davide's approval: nothing here ships until it is approved by ear.</p>"
        "<table>" + "".join(rows) + "</table>\n", encoding="utf-8")


if __name__ == "__main__":
    main()
