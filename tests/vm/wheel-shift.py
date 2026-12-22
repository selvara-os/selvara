#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""How far the content of a window moved between two screenshots.

Usage: wheel-shift.py BEFORE.png AFTER.png X0 Y0 X1 Y1 [NOTCHES]
       wheel-shift.py --self-test

Compares the rectangle X0,Y0-X1,Y1 (a list or page, without the sidebar
and the scroll bar) of the two pictures and prints the vertical shift in
pixels that makes them match best (positive: the content moved up, as it
does when scrolling down), and the shift per notch when NOTCHES is given.
Used by the wheel check of the combined test: N notches in Settings, in the
Store and in Files must move the content the same distance.
"""

import sys

import numpy
from PIL import Image


def shift(before, after, max_shift=1200):
    """The vertical shift s such that after[y] == before[y + s]."""
    best, best_error = 0, None
    height = before.shape[0]
    for s in range(-max_shift, max_shift + 1):
        if abs(s) >= height - 8:
            continue
        a = before[max(s, 0):height + min(s, 0)]
        b = after[max(-s, 0):height + min(-s, 0)]
        error = float(numpy.abs(a - b).mean())
        if best_error is None or error < best_error:
            best, best_error = s, error
    return best


def grey(path, box):
    image = Image.open(path).convert("L").crop(box)
    return numpy.asarray(image, dtype=numpy.float32)


def main(argv):
    if argv[1:] == ["--self-test"]:
        rng = numpy.random.default_rng(1)
        page = rng.random((900, 40)).astype(numpy.float32)
        assert shift(page[0:500], page[137:637]) == 137, "scrolling down"
        assert shift(page[200:700], page[63:563]) == -137, "scrolling up"
        print("ok")
        return 0
    if len(argv) not in (7, 8):
        print(__doc__, file=sys.stderr)
        return 2
    box = tuple(int(v) for v in argv[3:7])
    moved = shift(grey(argv[1], box), grey(argv[2], box))
    if len(argv) == 8:
        print(f"{moved} px, {moved / int(argv[7]):.1f} px per notch")
    else:
        print(f"{moved} px")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
