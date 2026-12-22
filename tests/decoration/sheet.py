#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""A review sheet of the dot-matrix window buttons from the decoration's
own offscreen pictures (render-decoration).

Usage: sheet.py RENDERS_DIR OUTPUT_DIR FONT_DIR

Writes OUTPUT_DIR/sheet.png: for the dark and the light appearance, the
left end of the title bar at 1.0, 1.25, 1.5 and 2.0, at rest and lit,
first pixel for pixel and then enlarged four times without smoothing so
the dots and their pixels can be seen; and one title bar of each side.
Each crop is also saved alone as OUTPUT_DIR/<variant>-<scale>-<state>.png
(pixel for pixel). The pictures are a creative asset pending Davide's
approval, and the sheet says so.
"""

import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

SCALES = ("1.00", "1.25", "1.50", "2.00")
ZOOM = 4
CROP_LOGICAL = 90  # the three buttons and a little title bar
PAD = 24


def main(argv):
    if len(argv) != 4:
        sys.stderr.write(__doc__)
        return 2
    renders, output, fonts = Path(argv[1]), Path(argv[2]), Path(argv[3])
    output.mkdir(parents=True, exist_ok=True)
    title_font = ImageFont.truetype(str(fonts / "Geist-SemiBold.ttf"), 26)
    label_font = ImageFont.truetype(str(fonts / "Geist-Medium.ttf"), 16)
    note_font = ImageFont.truetype(str(fonts / "Geist-Regular.ttf"), 16)

    blocks = []
    for variant in ("dark", "light"):
        rows = []
        for scale in SCALES:
            cells = []
            for state in ("rest", "lit"):
                image = Image.open(renders / f"{variant}-{scale}-left-{state}.png").convert("RGB")
                width = round(CROP_LOGICAL * float(scale))
                crop = image.crop((0, 0, width, image.height))
                crop.save(output / f"{variant}-{scale}-{state}.png")
                cells.append((state, crop, crop.resize((crop.width * ZOOM, crop.height * ZOOM), Image.NEAREST)))
            rows.append((scale, cells))
        sides = [Image.open(renders / f"{variant}-1.00-{side}-lit.png").convert("RGB") for side in ("left", "right")]
        blocks.append((variant, rows, sides))

    zoom_width = max(c[2].width for _v, rows, _s in blocks for _sc, cells in rows for c in cells)
    small_width = max(c[1].width for _v, rows, _s in blocks for _sc, cells in rows for c in cells)
    side_width = max(s.width for _v, _r, sides in blocks for s in sides)
    column = 90 + small_width + PAD + zoom_width
    sheet_width = PAD * 3 + column * 2
    row_height = max(c[2].height for _v, rows, _s in blocks for _sc, cells in rows for c in cells) + PAD
    block_height = 40 + len(SCALES) * row_height + 30 + 2 * (sides[0].height + 12) + PAD
    sheet_height = 110 + 2 * block_height + 40
    sheet_width = max(sheet_width, side_width + 2 * PAD)
    sheet = Image.new("RGB", (sheet_width, sheet_height), (250, 250, 250))
    draw = ImageDraw.Draw(sheet)
    draw.text((PAD, 24), "Window controls: dot-matrix buttons", font=title_font, fill=(28, 28, 30))
    draw.text((PAD, 62), "Creative asset, pending Davide's approval. Drawn by the decoration plugin offscreen "
                         "(render-decoration); left: pixel for pixel, right: four times, no smoothing.",
              font=note_font, fill=(90, 90, 96))

    y = 110
    for variant, rows, sides in blocks:
        ground = (28, 28, 30) if variant == "dark" else (242, 242, 244)
        ink = (242, 242, 242) if variant == "dark" else (28, 28, 30)
        draw.rectangle((PAD // 2, y - 8, sheet_width - PAD // 2, y + block_height - PAD), fill=ground)
        draw.text((PAD, y), f"{variant.capitalize()} appearance", font=label_font, fill=ink)
        y += 40
        for scale, cells in rows:
            x = PAD
            for state, small, zoomed in cells:
                draw.text((x, y), f"{float(scale):g}x {'at rest' if state == 'rest' else 'pointer over the window'}",
                          font=label_font, fill=ink)
                sheet.paste(small, (x, y + 24))
                sheet.paste(zoomed, (x + 90 + small_width, y))
                x += column + PAD
            y += row_height
        draw.text((PAD, y), "1x, lit, buttons on the left and on the right", font=label_font, fill=ink)
        y += 30
        for side in sides:
            sheet.paste(side, (PAD, y))
            y += side.height + 12
        y += PAD
    sheet.save(output / "sheet.png")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
