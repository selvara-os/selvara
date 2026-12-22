#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""What the user sees of the shell's animations (ADR-0416).

    seen.py SCREEN MARKS

SCREEN is a recording of devvm.sh record (SCREEN.npy, SCREEN.times); MARKS
holds one "name host-time" line per input, in order, the last one "end".
For every mark but the last, from its input to the next one, prints

    name first settled p95 frames

first: ms from the input command to the first visibly changed frame;
settled: ms from the input command to the last visibly changed frame (the
animation at rest); p95: the 95th percentile of the gaps between visibly
changed frames while it moves (its pacing as seen); frames: how many
changed. -1 where nothing changed. The top bar is left out: its clock and
button states are not the animations measured. Also prints
"recorder longest-gap-ms" between the first and the last input, to show
that the recording kept its pace.
"""
import sys

import numpy as np

THRESHOLD = 12      # grey level difference that counts as a change
MIN_PIXELS = 40     # changed pixels, of the quarter-size frame
TOP_BAR_ROWS = 10   # 40 screen pixels


def main(argv):
    if len(argv) != 3:
        sys.stderr.write(__doc__)
        return 2
    times = np.loadtxt(argv[1] + ".times")
    frames = np.load(argv[1] + ".npy")[:, TOP_BAR_ROWS:, :].astype(np.int16)
    count = min(len(times), len(frames))
    times, frames = times[:count], frames[:count]
    changed = np.zeros(count, dtype=bool)
    if count > 1:
        diff = (np.abs(frames[1:] - frames[:-1]) > THRESHOLD).reshape(count - 1, -1).sum(axis=1)
        changed[1:] = diff >= MIN_PIXELS
    marks = [(line.split()[0], float(line.split()[1])) for line in open(argv[2]) if line.strip()]
    # The recording's own pace, from the first input to the last (its
    # start, before any input, may take a moment).
    inside = times[(times >= marks[0][1]) & (times <= marks[-1][1])] if marks else times
    print(f"recorder {np.max(np.diff(inside)) * 1000 if len(inside) > 1 else 0:.0f}")
    for (name, start), (_, end) in zip(marks, marks[1:]):
        index = np.nonzero(changed & (times >= start) & (times < end - 0.1))[0]
        if len(index) == 0:
            print(f"{name} -1 -1 -1 0")
            continue
        seen = times[index]
        gaps = np.sort(np.diff(seen) * 1000)
        p95 = gaps[min(len(gaps) - 1, int(len(gaps) * 0.95))] if len(gaps) else 0
        print(f"{name} {(seen[0] - start) * 1000:.0f} {(seen[-1] - start) * 1000:.0f} {p95:.0f} {len(index)}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
