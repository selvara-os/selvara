#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Screen checks on the host, on screenshots of the test VM (Pillow).

Usage:
  pixels.py bare FILE            top 60 and bottom 140 rows are the colour of
                                 the middle of the screen (nothing of the
                                 shell is drawn there); prints the share
                                 that differs, exit 0 when it is under 0.5%
  pixels.py attached FILE        prints "attached" when the top bar reaches
                                 both corners (the corner pixels look like
                                 the middle of the bar), "floating" when
                                 not, with the colour distances
  pixels.py diff A B X0 Y0 X1 Y1 prints the number of pixels that differ
                                 between the same region of two pictures
  pixels.py red FILE Y0          prints the number of strongly red pixels
                                 from row Y0 down (a count badge)
"""

import sys

from PIL import Image


def distance(a, b):
    return sum(abs(p - q) for p, q in zip(a[:3], b[:3]))


def main(argv):
    image = Image.open(argv[2 if argv[1] == "diff" else 2]).convert("RGB")
    width, height = image.size
    px = image.load()
    mode = argv[1]
    if mode == "bare":
        ref = px[width // 2, height // 2]
        rows = list(range(0, 60)) + list(range(height - 140, height))
        bad = sum(1 for y in rows for x in range(0, width, 2) if distance(px[x, y], ref) > 24)
        total = len(rows) * len(range(0, width, 2))
        share = bad / total
        print("different=%.4f reference=%s" % (share, ref))
        return 0 if share < 0.005 else 1
    if mode == "attached":
        mid = px[width // 2, 4]
        left = distance(px[2, 4], mid)
        right = distance(px[width - 3, 4], mid)
        print("%s left=%d right=%d" % ("attached" if left < 30 and right < 30 else "floating", left, right))
        return 0
    if mode == "diff":
        other = Image.open(argv[3]).convert("RGB")
        qx = [int(v) for v in argv[4:8]]
        a, b = image.crop(qx).load(), other.crop(qx).load()
        count = sum(1 for y in range(qx[3] - qx[1]) for x in range(qx[2] - qx[0]) if distance(a[x, y], b[x, y]) > 30)
        print(count)
        return 0
    if mode == "red":
        y0 = int(argv[3])
        print(sum(1 for y in range(y0, height) for x in range(width) if px[x, y][0] > 200 and px[x, y][1] < 90 and px[x, y][2] < 90))
        return 0
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv))
