#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Judges the pictures crossfade.qml saved.

Usage: crossfade.py DIR

Passes when the first picture is the light one and the last the dark one
(clearly different), and the picture in the middle of the change is neither
the background colour nor black: the old picture stayed while the new one
faded in. Prints the reason and exits 1 otherwise.
"""
import sys
from pathlib import Path

from PIL import Image, ImageStat


def mean(path: Path):
    return ImageStat.Stat(Image.open(path).convert("RGB")).mean


def main(argv) -> int:
    directory = Path(argv[1])
    try:
        light, middle, dark = (mean(directory / f"cf-{name}.png") for name in ("light", "middle", "dark"))
    except FileNotFoundError as error:
        print(f"crossfade: FAILED no picture saved: {error}")
        return 1
    print("crossfade: light", [round(v) for v in light], "middle", [round(v) for v in middle], "dark", [round(v) for v in dark])
    if sum(light) < sum(dark) + 60:
        print("crossfade: FAILED the light and dark pictures do not differ")
        return 1
    if abs(middle[0] - 255) < 8 and abs(middle[1]) < 8 and abs(middle[2] - 255) < 8:
        print("crossfade: FAILED the window showed its background during the change")
        return 1
    if sum(middle) < 15:
        print("crossfade: FAILED the picture went black during the change")
        return 1
    if not (sum(dark) + 8 < sum(middle) < sum(light) - 8):
        print("crossfade: FAILED the middle of the change is not between the two pictures")
        return 1
    print("crossfade: ok")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
