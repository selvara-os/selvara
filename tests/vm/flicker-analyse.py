#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Counts one-frame drops of a shell surface in a screen recording.

    flicker-analyse.py RECORDING X0 Y0 X1 Y1

RECORDING is the base name written by devvm.sh record (RECORDING.npy,
quarter-size grey frames, and RECORDING.times). X0 Y0 X1 Y1 is the area of
the surface in screen pixels. The first frame is the screen without the
surface. For every frame the mean difference from that first frame inside
the area tells how much of the surface is shown. A drop is a frame where
the surface shows less than 60 % of the most it showed in the eight frames
around it while, within four frames before and after it, it showed more
than 85 %: the surface went missing and came back, which neither opening
nor closing does. Prints the capture rate, one line per drop and a last
line "drops N"."""
import sys

import numpy as np


def main(argv):
    if len(argv) != 6:
        sys.stderr.write(__doc__)
        return 2
    base = argv[1]
    x0, y0, x1, y1 = (int(v) // 4 for v in argv[2:6])
    frames = np.load(base + ".npy")
    times = np.loadtxt(base + ".times", ndmin=1)
    if len(frames) < 3:
        print("drops 0 (no frames)")
        return 1
    area = frames[:, y0:y1, x0:x1].astype(np.int16)
    signal = np.abs(area - area[0]).mean(axis=(1, 2))
    span = times[-1] - times[0]
    gaps = np.diff(times)
    print(f"frames {len(frames)} over {span:.1f} s: {len(frames) / max(span, 1e-6):.1f} per second,"
          f" longest gap {gaps.max() * 1000:.0f} ms")
    # Too little shown to judge (the surface never opened in this area).
    floor = max(4.0, 0.15 * float(signal.max()))
    drops = 0
    i = 4
    while i < len(signal) - 4:
        local = signal[max(0, i - 8): i + 9].max()
        if local >= floor and signal[i] < 0.6 * local:
            before = signal[i - 4: i].max()
            after = signal[i + 1: i + 5].max()
            if before > 0.85 * local and after > 0.85 * local:
                drops += 1
                print(f"drop at frame {i} (t={times[i] - times[0]:.3f} s): shown {signal[i]:.1f}"
                      f" of {local:.1f}, before {before:.1f}, after {after:.1f}")
                i += 4
                continue
        i += 1
    print(f"drops {drops}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
