#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Reads a screen recording of the dev VM (devvm.sh record: NAME.npy grey
frames and NAME.times) and describes each burst of motion in it.

Usage: motion.py NAME MIN_BURSTS MIN_FRAMES MIN_MS MAX_MS MAX_GAP_MS
A burst is a run of frames that differ from the one before (mean grey
change over 0.15) with no pause over 0.5 s; changes in the first second
are ignored (the recording starting). Prints one line per burst and exits 0
when there are at least MIN_BURSTS bursts and the first MIN_BURSTS each
have at least MIN_FRAMES changed frames, last between MIN_MS and MAX_MS
milliseconds, with no gap between changed frames over MAX_GAP_MS.
"""
import sys

import numpy as np


def bursts(name):
    frames = np.load(name + ".npy", mmap_mode="r")
    times = np.loadtxt(name + ".times")
    frames = frames[:len(times)]
    times = times - times[0]
    changed = []
    for i in range(1, len(frames)):
        if times[i] > 1.0 and float(np.abs(frames[i].astype(np.int16) - frames[i - 1].astype(np.int16)).mean()) > 0.15:
            changed.append(i)
    out = []
    for i in changed:
        if out and times[i] - times[out[-1][-1]] <= 0.5:
            out[-1].append(i)
        else:
            out.append([i])
    return times, out


def main():
    name = sys.argv[1]
    want, min_frames, min_ms, max_ms, max_gap = (int(v) for v in sys.argv[2:7])
    times, found = bursts(name)
    ok = len(found) >= want
    print(f"{name}: {len(found)} bursts (need {want})")
    for k, b in enumerate(found):
        ms = (times[b[-1]] - times[b[0]]) * 1000
        gaps = [(times[b[j + 1]] - times[b[j]]) * 1000 for j in range(len(b) - 1)]
        top = max(gaps) if gaps else 0
        good = len(b) >= min_frames and min_ms <= ms <= max_ms and top <= max_gap
        print(f"  burst {k}: t={times[b[0]]:.2f}s frames={len(b)} duration={ms:.0f} ms max gap={top:.0f} ms {'ok' if good else 'OUT OF BOUNDS'}")
        if k < want and not good:
            ok = False
    sys.exit(0 if ok else 1)


if __name__ == "__main__":
    main()
