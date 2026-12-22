#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Make the login and lock screen variants of the wallpapers.

Usage: greeter-backdrops.py SOURCE_DIR OUTPUT_DIR

The login and lock screens show the wallpaper heavily blurred; blurred,
the "SelvaraOS" wordmark drawn in each wallpaper turns into a smear
(ADR-0216). For every wallpaper package in SOURCE_DIR whose wordmark box
is listed below, this writes OUTPUT_DIR/<package>/contents/greeter/ and
greeter_dark/ with a 1920x1080 JPEG of the master in which the wordmark
is painted over with its surroundings: the smooth light and colour come
from the four sides of the box (a Coons patch) and the fine grain from a
patch of the picture next to the box, so the area
cannot be told apart even unblurred (the live desktop shows grafite's
variant as it is, ADR-0300). The greeters decode the picture at a quarter
of the screen size, so 1920x1080 is enough for a 3840x2160 screen.
"""

import sys
from pathlib import Path

from PIL import Image, ImageChops, ImageDraw, ImageFilter

# The wordmark of each wallpaper, as a box in its 3840x2160 masters (the
# same place in the light and dark versions), with a margin added below.
WORDMARKS = {
    "aurora": (704, 360, 1256, 496),
    "colline": (1680, 1112, 2160, 1224),
    "dendro": (1640, 928, 2440, 1104),
    "grafite": (640, 976, 1520, 1200),
    "nucleo": (1520, 1440, 2320, 1640),
    "rings": (640, 1000, 1128, 1120),
    "vetro": (1640, 1624, 2200, 1760),
}
# A wallpaper of concentric rings: a Coons patch breaks the rings that cross
# the box, so the box takes the same rings from the picture turned by a few
# degrees around their centre (3840x2160 coordinates, degrees).
ROTATED = {
    "rings": ((3040, 1700), -6),
}
MARGIN = 40
SIZE = (1920, 1080)


def grain_patch(image: Image.Image, box):
    """The fine detail (grain, noise) of a patch of the picture the size of
    box, taken right above it or, at the top edge, right below, as an image
    around mid grey (128 is no change)."""
    x0, y0, x1, y1 = box
    height = y1 - y0
    top = y0 - height if y0 - height >= 0 else min(image.height - height, y1)
    patch = image.crop((x0, top, x1, top + height))
    smooth = patch.filter(ImageFilter.GaussianBlur(6))
    return ImageChops.subtract(patch, smooth, scale=1, offset=128)


def edge(image: Image.Image, strip) -> list:
    """The average colour along a strip of pixels next to the box, smoothed
    so that no grain or noise of the picture goes into the fill."""
    picture = image.crop(strip)
    horizontal = picture.width >= picture.height
    line = picture.resize((picture.width, 1) if horizontal else (1, picture.height), Image.BOX)
    line = line.filter(ImageFilter.GaussianBlur(4))
    length = line.width if horizontal else line.height
    return [line.getpixel((i, 0) if horizontal else (0, i)) for i in range(length)]


def fill(image: Image.Image, box) -> Image.Image:
    """Paint over box with the light and colour of its four sides (a Coons
    patch between them: right for the smooth gradients behind the
    wordmarks) and the grain of the picture next to it."""
    image = image.convert("RGB")
    x0, y0, x1, y1 = box
    width, height = x1 - x0, y1 - y0
    band = 8
    top = edge(image, (x0, y0 - band, x1, y0))
    bottom = edge(image, (x0, y1, x1, y1 + band))
    left = edge(image, (x0 - band, y0, x0, y1))
    right = edge(image, (x1, y0, x1 + band, y1))
    smooth = Image.new("RGB", (width, height))
    pixels = smooth.load()
    corners = (top[0], top[-1], bottom[0], bottom[-1])
    for y in range(height):
        v = y / max(1, height - 1)
        for x in range(width):
            u = x / max(1, width - 1)
            pixels[x, y] = tuple(int(round(
                (1 - v) * top[x][c] + v * bottom[x][c] + (1 - u) * left[y][c] + u * right[y][c]
                - ((1 - u) * (1 - v) * corners[0][c] + u * (1 - v) * corners[1][c]
                   + (1 - u) * v * corners[2][c] + u * v * corners[3][c]))) for c in range(3))
    grained = ImageChops.add(smooth, grain_patch(image, box), scale=1, offset=-128)
    result = image.copy()
    result.paste(grained, (x0, y0))
    # Soften the box's edge so the fill blends into the picture.
    mask = Image.new("L", image.size, 255)
    ImageDraw.Draw(mask).rectangle((x0 + band, y0 + band, x1 - band, y1 - band), fill=0)
    mask = mask.filter(ImageFilter.GaussianBlur(band / 2))
    return Image.composite(image, result, mask)


def fill_rotated(image: Image.Image, box, centre, degrees) -> Image.Image:
    """Paint over box with the picture turned around centre: for rings
    around that centre, the same rings continue through the box."""
    turned = image.rotate(degrees, center=centre, resample=Image.BICUBIC)
    mask = Image.new("L", image.size, 0)
    ImageDraw.Draw(mask).rectangle(box, fill=255)
    mask = mask.filter(ImageFilter.GaussianBlur(14))
    return Image.composite(turned, image, mask)


def main(argv) -> int:
    if len(argv) != 3:
        sys.stderr.write(__doc__)
        return 2
    source, output = Path(argv[1]), Path(argv[2])
    for package in sorted(path for path in source.iterdir() if path.is_dir()):
        key = package.name.rsplit("-", 1)[-1]
        # A wallpaper without a wordmark box is only scaled: the login
        # screen can show any shipped wallpaper (Settings > Wallpaper).
        wordmark = WORDMARKS.get(key)
        for variant, target in (("images", "greeter"), ("images_dark", "greeter_dark")):
            directory = package / "contents" / variant
            masters = sorted(directory.glob("*.png")) or sorted(directory.glob("*.jpg"))
            if not masters:
                continue
            with Image.open(masters[-1]) as master:
                picture = master.convert("RGB")
                if wordmark:
                    x0, y0, x1, y1 = wordmark
                    scale = master.size[0] / 3840
                    box = (int((x0 - MARGIN) * scale), int((y0 - MARGIN) * scale),
                           int((x1 + MARGIN) * scale), int((y1 + MARGIN) * scale))
                    if key in ROTATED:
                        centre, degrees = ROTATED[key]
                        picture = fill_rotated(picture, box, (centre[0] * scale, centre[1] * scale), degrees)
                    else:
                        picture = fill(picture, box)
                picture = picture.resize(SIZE, Image.LANCZOS)
            directory = output / package.name / "contents" / target
            directory.mkdir(parents=True, exist_ok=True)
            picture.save(directory / f"{SIZE[0]}x{SIZE[1]}.jpg", quality=92 if wordmark else 80, optimize=True)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
