#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Corner check for rounded surfaces (Nightly 2.2).

A rounded button, popup, menu or window must leave its four corners, outside
the rounded shape, exactly as the wallpaper behind it. The check compares a
screenshot with the surface open (OPEN) to one without it (CLOSED), both over
the same plain wallpaper, and counts the pixels in the four corner regions
that are outside the rounded shape and differ from the wallpaper.

Usage:
  corners.py CLOSED OPEN RADIUS NAME GRID_DIR [X0 Y0 X1 Y1]
    CLOSED, OPEN  screenshots of the same screen
    RADIUS        the corner radius of the shape in pixels (at 100%)
    NAME          name of the crop saved in GRID_DIR (NAME.png, 200%)
    X0 Y0 X1 Y1   where to look (default: the whole screen)
Prints "NAME bbox=... bad=N"; exit 0 when N is 0.
"""

import os
import sys

from PIL import Image

# A pixel belongs to the surface when it differs this much from the closed
# screenshot (sum of channel distances): the shadow, which is faint, does not.
SHAPE = int(os.environ.get("CORNER_SHAPE", "90"))
# A pixel at a corner is wrong when it differs this much, in the same unit.
WRONG = int(os.environ.get("CORNER_WRONG", "60"))


def distance(a, b):
    return sum(abs(p - q) for p, q in zip(a[:3], b[:3]))


def main(argv):
    opened = Image.open(argv[2]).convert("RGB")
    # CLOSED may be "color:R,G,B": the plain wallpaper itself.
    if argv[1].startswith("color:"):
        closed = Image.new("RGB", opened.size, tuple(int(v) for v in argv[1][6:].split(",")))
    else:
        closed = Image.open(argv[1]).convert("RGB")
    radius = int(argv[3])
    name = argv[4]
    grid = argv[5]
    box = tuple(int(v) for v in argv[6:10]) if len(argv) >= 10 else (0, 0) + closed.size
    cp, op = closed.load(), opened.load()
    xs, ys = [], []
    for y in range(box[1], box[3]):
        for x in range(box[0], box[2]):
            # The pointer the screenshot leaves in the middle of the screen.
            if 930 <= x <= 1000 and 530 <= y <= 590:
                continue
            if distance(cp[x, y], op[x, y]) > SHAPE:
                xs.append(x)
                ys.append(y)
    if not xs:
        print(f"{name} bbox=none bad=-1")
        return 2
    left, right, top, bottom = min(xs), max(xs), min(ys), max(ys)
    bad = 0
    marked = opened.copy()
    mp = marked.load()
    # The outside of a rounded corner: inside the radius x radius square at
    # the corner, farther from the circle's centre than the radius (plus one
    # pixel for the edge's smoothing).
    for cx, cy, sx, sy in ((left + radius, top + radius, -1, -1), (right - radius, top + radius, 1, -1),
                           (left + radius, bottom - radius, -1, 1), (right - radius, bottom - radius, 1, 1)):
        for dy in range(radius + 1):
            for dx in range(radius + 1):
                x, y = cx + sx * dx, cy + sy * dy
                if not (0 <= x < opened.width and 0 <= y < opened.height):
                    continue
                if (dx * dx + dy * dy) ** 0.5 > radius + 3.0 and distance(cp[x, y], op[x, y]) > WRONG:
                    bad += 1
                    mp[x, y] = (255, 0, 255)
    pad = 6
    crop = (max(0, left - pad), max(0, top - pad), min(opened.width, right + pad + 1), min(opened.height, bottom + pad + 1))
    os.makedirs(grid, exist_ok=True)
    shown = (marked if bad else opened).crop(crop)
    shown.resize((shown.width * 2, shown.height * 2), Image.NEAREST).save(os.path.join(grid, f"{name}.png"))
    print(f"{name} bbox={left},{top},{right},{bottom} bad={bad}")
    return 0 if bad == 0 else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv))
