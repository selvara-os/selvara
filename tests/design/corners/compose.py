# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Before and after of the corner check, for review: for every corner that
failed in the BEFORE run, the same place of the same window in BEFORE and
AFTER, enlarged, side by side, with the run, the state and the control.

Usage: compose.py BEFORE AFTER SHEET.png [MAX]
BEFORE and AFTER are renderer directories of check.sh (out/corners/opengl).
The pictures are the windows at rest (normal state); a failure seen only in
the hover or pressed state is shown by its own crop (fail-*.png) instead.
"""

import pathlib
import re
import sys

from PIL import Image, ImageDraw

ZOOM = 10
SIDE = 18
FAIL = re.compile(r"^FAIL (\S+) (\S+) (.*) (top-left|top-right|bottom-left|bottom-right): \d+ pixels, pixel (\d+),(\d+) ")


def crop(window: pathlib.Path, x: int, y: int) -> Image.Image:
    image = Image.open(window).convert("RGB")
    box = (x - SIDE // 2, y - SIDE // 2, x + SIDE // 2, y + SIDE // 2)
    return image.crop(box).resize((SIDE * ZOOM, SIDE * ZOOM), Image.NEAREST)


def main() -> int:
    before, after, sheet_path = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2]), pathlib.Path(sys.argv[3])
    limit = int(sys.argv[4]) if len(sys.argv) > 4 else 24
    rows = []
    seen = set()
    for report in sorted(before.glob("*.txt")):
        if report.name.startswith("log-"):
            continue
        for line in report.read_text(encoding="utf-8").splitlines():
            match = FAIL.match(line)
            if not match:
                continue
            tag, state, what, corner, x, y = match.groups()
            key = (tag, what.split(" at ")[0], corner)
            if key in seen:
                continue
            seen.add(key)
            window = f"{tag}-window1.png"
            if (before / window).exists() and (after / window).exists():
                rows.append((f"{tag} {state} {corner}: {what[:70]}", crop(before / window, int(x), int(y)), crop(after / window, int(x), int(y))))
            if len(rows) >= limit:
                break
        if len(rows) >= limit:
            break
    if not rows:
        print("no failing corners in the before run")
        return 0
    cell = SIDE * ZOOM
    width = cell * 2 + 30
    height = len(rows) * (cell + 34) + 30
    sheet = Image.new("RGB", (width * 2 if len(rows) > 8 else width, height if len(rows) <= 8 else (len(rows) + 1) // 2 * (cell + 34) + 30), "white")
    draw = ImageDraw.Draw(sheet)
    draw.text((10, 8), "before (left) and after (right), 10x", fill="black")
    for index, (label, left, right) in enumerate(rows):
        column = index // ((len(rows) + 1) // 2) if len(rows) > 8 else 0
        row = index % ((len(rows) + 1) // 2) if len(rows) > 8 else index
        x0 = column * width + 10
        y0 = 30 + row * (cell + 34)
        draw.text((x0, y0), label, fill="black")
        sheet.paste(left, (x0, y0 + 14))
        sheet.paste(right, (x0 + cell + 10, y0 + 14))
    sheet.save(sheet_path)
    print(f"{sheet_path}: {len(rows)} corners")
    return 0


if __name__ == "__main__":
    sys.exit(main())
