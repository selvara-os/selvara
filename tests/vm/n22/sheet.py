#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Makes one contact sheet per colour scheme from the screenshots of the
combined Nightly 2.2 test.

Usage: sheet.py GRID_DIR
Reads GRID_DIR/dark-*.png and GRID_DIR/light-*.png (one per changed
component, named <scheme>-<area>-<name>.png) and writes dark-sheet.png and
light-sheet.png, every picture scaled to fit a 480 x 300 cell with its
name under it.
"""
import sys
from pathlib import Path

from PIL import Image, ImageDraw

CELL_W, CELL_H, LABEL, COLUMNS = 480, 300, 18, 4


def sheet(grid, scheme):
    files = sorted(f for f in grid.glob(f"{scheme}-*.png") if not f.name.endswith("-sheet.png"))
    if not files:
        print(f"{scheme}: no pictures")
        return
    rows = (len(files) + COLUMNS - 1) // COLUMNS
    out = Image.new("RGB", (COLUMNS * CELL_W, rows * (CELL_H + LABEL)), (128, 128, 128))
    draw = ImageDraw.Draw(out)
    for i, f in enumerate(files):
        image = Image.open(f).convert("RGB")
        image.thumbnail((CELL_W - 4, CELL_H - 4))
        x, y = (i % COLUMNS) * CELL_W, (i // COLUMNS) * (CELL_H + LABEL)
        out.paste(image, (x + 2, y + 2))
        draw.text((x + 4, y + CELL_H), f.stem[len(scheme) + 1:], fill=(255, 255, 255))
    out.save(grid / f"{scheme}-sheet.png")
    print(f"{scheme}: {len(files)} pictures in {scheme}-sheet.png")


def main():
    grid = Path(sys.argv[1])
    for scheme in ("dark", "light"):
        sheet(grid, scheme)


if __name__ == "__main__":
    main()
