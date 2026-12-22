#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Composes the installer's slides from pictures of the real apps.

Usage: compose-slides.py WALLPAPER OUTDIR NAME=PICTURE[:full|:glass=X0,Y0,X1,Y1[/...]] ...

PICTURE is a picture of an app's window taken with grab-windows; its
see-through parts (glass) are laid over the blurred wallpaper, as the
compositor would draw them, and the window gets rounded corners and a
soft shadow on the wallpaper. ":full" marks a picture of the whole
screen (launcher, Welcome), which fills the slide. Pictures taken
offscreen have no transparency: their glass was drawn over black.
":glass=" names those areas (in the picture's pixels); there the blurred
wallpaper is added for the share the glass lets through. Writes NAME.jpg at
1600x900 for each.
"""

import sys
from pathlib import Path

from PIL import Image, ImageChops, ImageDraw, ImageFilter

WIDTH, HEIGHT = 1600, 900
# The slide's corners, rounded on the installer's ground (#1C1C1E, the
# design tokens' contentDark): the slideshow then needs no shader to round
# them, so they stay round on a computer without graphics acceleration.
CORNER = 22
GROUND = (0x1C, 0x1C, 0x1E)


def rounded_mask(size, radius):
    mask = Image.new("L", size, 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, size[0] - 1, size[1] - 1), radius, fill=255)
    return mask


# How much of what is behind the glass shows through (Tokens.glass, dark).
THROUGH = 0.42


def compose(wallpaper, picture, full, glass=()):
    if full:
        return picture.convert("RGB").resize((WIDTH, HEIGHT), Image.LANCZOS)
    back = wallpaper.copy()
    scale = min(WIDTH * 0.78 / picture.width, HEIGHT * 0.80 / picture.height)
    size = (round(picture.width * scale), round(picture.height * scale))
    window = picture.convert("RGB").resize(size, Image.LANCZOS)
    x, y = (WIDTH - size[0]) // 2, (HEIGHT - size[1]) // 2 - 10
    blurred = back.crop((x, y, x + size[0], y + size[1])).filter(ImageFilter.GaussianBlur(28))
    for x0, y0, x1, y1 in glass:
        box = tuple(round(v * scale) for v in (x0, y0, x1, y1))
        light = blurred.crop(box).point(lambda v: v * THROUGH)
        window.paste(ImageChops.add(window.crop(box), light), box[:2])
    behind = window.convert("RGBA")
    mask = rounded_mask(size, 16)
    shadow = Image.new("RGBA", (WIDTH, HEIGHT), (0, 0, 0, 0))
    shade = Image.new("RGBA", size, (0, 0, 0, 150))
    shadow.paste(shade, (x, y + 14), mask)
    shadow = shadow.filter(ImageFilter.GaussianBlur(24))
    out = back.convert("RGBA")
    out.alpha_composite(shadow)
    # A hairline rim, as the glass edge.
    rim = Image.new("RGBA", size, (255, 255, 255, 0))
    ImageDraw.Draw(rim).rounded_rectangle((0, 0, size[0] - 1, size[1] - 1), 16, outline=(255, 255, 255, 40), width=1)
    behind.alpha_composite(rim)
    out.paste(behind, (x, y), mask)
    return out.convert("RGB")


def main():
    wallpaper = Image.open(sys.argv[1]).convert("RGB").resize((WIDTH, HEIGHT), Image.LANCZOS)
    outdir = Path(sys.argv[2])
    outdir.mkdir(parents=True, exist_ok=True)
    for item in sys.argv[3:]:
        name, spec = item.split("=", 1)
        glass = []
        if ":glass=" in spec:
            spec, boxes = spec.split(":glass=", 1)
            glass = [tuple(int(v) for v in box.split(",")) for box in boxes.split("/")]
        full = spec.endswith(":full")
        path = spec[:-5] if full else spec
        slide = compose(wallpaper, Image.open(path), full, glass)
        ground = Image.new("RGB", slide.size, GROUND)
        ground.paste(slide, (0, 0), rounded_mask(slide.size, CORNER))
        slide = ground
        slide.save(outdir / f"{name}.jpg", quality=84, optimize=True, progressive=True)
        print(name, (outdir / f"{name}.jpg").stat().st_size // 1024, "KiB")


if __name__ == "__main__":
    main()
