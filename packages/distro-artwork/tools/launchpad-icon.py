#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Write the Launchpad icon of @DISTRO_NAME@ in its light and dark versions.

Usage: launchpad-icon.py OUTPUT_DIR

A rounded square plate, white on the light theme and graphite on the dark
one, with a grid of three by three coloured tiles, each with a soft
vertical gradient, a light top edge and a faint shadow. The dock shows
the version that matches the theme, as macOS 26 adapts its icons. Writes
@DISTRO_ID@-launchpad.svg and @DISTRO_ID@-launchpad-dark.svg.
"""

import sys
from pathlib import Path

SIZE = 128
PLATE = 112
PLATE_RADIUS = 25
TILE = 24
GAP = 6
TILE_RADIUS = 6.5

# Tile colours, top and bottom of the gradient, row by row.
TILES = [
    ("#5BE07A", "#26BF4A"), ("#FFD54A", "#FFB000"), ("#FFA54F", "#FF7A18"),
    ("#FF6B5E", "#EE3428"), ("#CDD1D8", "#9BA1AB"), ("#FF73AA", "#EE3279"),
    ("#C47DFF", "#983CEF"), ("#55BBFF", "#1B88FF"), ("#52E2C2", "#15BD98"),
]

VARIANTS = {
    "": {
        "plate": ("#FFFFFF", "#ECECF1"),
        "rim": ("#000000", 0.10),
        "tile_shadow": 0.14,
        "tile_shade": 1.0,
    },
    "-dark": {
        "plate": ("#3C3C41", "#1F1F23"),
        "rim": ("#FFFFFF", 0.14),
        "tile_shadow": 0.45,
        "tile_shade": 0.9,
    },
}


def shade(colour, factor):
    value = colour.lstrip("#")
    rgb = [int(value[i:i + 2], 16) for i in (0, 2, 4)]
    return "#" + "".join("%02X" % max(0, min(255, round(c * factor))) for c in rgb)


def svg(variant):
    plate_top, plate_bottom = variant["plate"]
    inset = (SIZE - PLATE) / 2
    grid = 3 * TILE + 2 * GAP
    start = (SIZE - grid) / 2
    parts = [
        '<svg xmlns="http://www.w3.org/2000/svg" width="%d" height="%d" viewBox="0 0 %d %d">'
        % (SIZE, SIZE, SIZE, SIZE),
        "<defs>",
        '<linearGradient id="plate" x1="0" y1="0" x2="0" y2="1">'
        '<stop offset="0" stop-color="%s"/><stop offset="1" stop-color="%s"/></linearGradient>'
        % (plate_top, plate_bottom),
        '<linearGradient id="sheen" x1="0" y1="0" x2="0" y2="1">'
        '<stop offset="0" stop-color="#FFFFFF" stop-opacity="0.45"/>'
        '<stop offset="0.5" stop-color="#FFFFFF" stop-opacity="0"/></linearGradient>',
    ]
    for index, (top, bottom) in enumerate(TILES):
        parts.append(
            '<linearGradient id="t%d" x1="0" y1="0" x2="0" y2="1">'
            '<stop offset="0" stop-color="%s"/><stop offset="1" stop-color="%s"/></linearGradient>'
            % (index, shade(top, variant["tile_shade"]), shade(bottom, variant["tile_shade"])))
    parts.append("</defs>")
    parts.append(
        '<rect x="%g" y="%g" width="%d" height="%d" rx="%d" fill="url(#plate)" stroke="%s" stroke-opacity="%g" stroke-width="1"/>'
        % (inset, inset, PLATE, PLATE, PLATE_RADIUS, variant["rim"][0], variant["rim"][1]))
    for index in range(len(TILES)):
        x = start + (index % 3) * (TILE + GAP)
        y = start + (index // 3) * (TILE + GAP)
        parts.append(
            '<rect x="%g" y="%g" width="%d" height="%d" rx="%g" fill="#000000" fill-opacity="%g"/>'
            % (x, y + 1.2, TILE, TILE, TILE_RADIUS, variant["tile_shadow"]))
        parts.append(
            '<rect x="%g" y="%g" width="%d" height="%d" rx="%g" fill="url(#t%d)"/>'
            % (x, y, TILE, TILE, TILE_RADIUS, index))
        parts.append(
            '<rect x="%g" y="%g" width="%d" height="%d" rx="%g" fill="url(#sheen)"/>'
            % (x, y, TILE, TILE, TILE_RADIUS))
    parts.append("</svg>")
    return "\n".join(parts) + "\n"


def main(argv):
    if len(argv) != 2:
        sys.stderr.write(__doc__)
        return 2
    output = Path(argv[1])
    output.mkdir(parents=True, exist_ok=True)
    for suffix, variant in VARIANTS.items():
        (output / ("@DISTRO_ID@-launchpad%s.svg" % suffix)).write_text(svg(variant), encoding="utf-8")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
