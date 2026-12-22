#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Turn a rasterised logo into a two-colour ASCII logo for fastfetch.

Input: a square PNG of the logo (render the master SVG with rsvg-convert
first). Pixels close to the ring colour become "$1" text, pixels close to the
centre colour become "$2" text; fastfetch replaces $1 and $2 with its
logo colours. Characters carry the coverage of each cell, so the gaps
between the rings stay visible.

Usage: svg2ascii.py LOGO.png ROWS RING_HEX CENTRE_HEX > logo.txt
"""

import sys

from PIL import Image

# Terminal cells are about twice as tall as wide.
CELL_ASPECT = 2.0
# Coverage thresholds and the character drawn above each one.
RAMP = ((0.72, "#"), (0.45, "*"), (0.22, "+"))


def parse_hex(value):
    value = value.lstrip("#")
    return tuple(int(value[i:i + 2], 16) for i in (0, 2, 4))


def distance(a, b):
    return sum((x - y) ** 2 for x, y in zip(a, b))


def main(argv):
    if len(argv) != 5:
        sys.exit(__doc__)
    image = Image.open(argv[1]).convert("RGBA")
    rows = int(argv[2])
    ring, centre = parse_hex(argv[3]), parse_hex(argv[4])
    cols = round(rows * CELL_ASPECT * image.width / image.height)
    cell_w = image.width / cols
    cell_h = image.height / rows
    pixels = image.load()

    lines = []
    for row in range(rows):
        line = ""
        current = None
        for col in range(cols):
            x0, x1 = int(col * cell_w), int((col + 1) * cell_w)
            y0, y1 = int(row * cell_h), int((row + 1) * cell_h)
            weight = {1: 0.0, 2: 0.0}
            total = (x1 - x0) * (y1 - y0)
            for y in range(y0, y1):
                for x in range(x0, x1):
                    r, g, b, a = pixels[x, y]
                    if a < 32:
                        continue
                    group = 2 if distance((r, g, b), centre) < distance((r, g, b), ring) else 1
                    weight[group] += a / 255
            group = 1 if weight[1] >= weight[2] else 2
            coverage = weight[group] / total
            char = next((c for limit, c in RAMP if coverage >= limit), " ")
            if char != " " and group != current:
                line += f"${group}"
                current = group
            line += char
        lines.append(line.rstrip())
    print("\n".join(lines))


if __name__ == "__main__":
    main(sys.argv)
