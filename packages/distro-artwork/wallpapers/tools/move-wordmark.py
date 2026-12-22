#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Move the wordmark of shipped wallpapers away from the left edge.

Usage: move-wordmark.py WALLPAPERS_DIR FONTS_DIR

Screens narrower than 16:9 (16:10, 3:2, 4:3, 5:4) crop the sides of a 16:9
wallpaper, and the wordmark at 6% from the left was cut in half. This edits
the 3840x2160 masters once: run it only on masters that still carry the
wordmark at the old place. gen3d.py draws new stills at the new place.

For the 3D stills the wordmark is removed with its own shape (rendered from
the same SVG gen3d.py uses) and drawn again, blended in linear light as
gen3d.py blends it. Needs python3-pil and rsvg-convert.
"""

import importlib.util
import subprocess
import sys
import tempfile
from pathlib import Path

from PIL import Image, ImageChops, ImageFilter, ImageStat

OLD_X, NEW_X, Y, SIZE = 230, 694, 1060, 120
GRAFITE_SHIFT = 320
W, H = 3840, 2160
# The same colours and opacity as gen3d.py's THEMES.
LOGO = {"images": ("#24302a", 0.86), "images_dark": ("#e8efeb", 0.30)}
NAMES = ("arcs", "fern", "hills", "leaves", "pebbles", "rings", "rosette")


def logo_alpha(x, fonts):
    """The alpha of the mark and wordmark at x, as gen3d.py draws them."""
    colour = "#000000"
    lx, ly, sz = x, Y, SIZE
    sc = sz / 200.0
    svg = (f'<svg xmlns="http://www.w3.org/2000/svg" width="{W}" height="{H}" viewBox="0 0 {W} {H}">'
           f'<g transform="translate({lx - 100 * sc:.2f} {ly - 100 * sc:.2f}) scale({sc:.5f})">'
           f'<circle cx="100" cy="100" r="70" fill="none" stroke="{colour}" stroke-width="12" stroke-linecap="round" stroke-dasharray="380 60" transform="rotate(-30 100 100)"/>'
           f'<circle cx="100" cy="100" r="52" fill="none" stroke="{colour}" stroke-width="12" stroke-linecap="round" stroke-dasharray="280 47" transform="rotate(60 100 100)"/>'
           f'<circle cx="100" cy="100" r="34" fill="none" stroke="{colour}" stroke-width="12" stroke-linecap="round" stroke-dasharray="180 34" transform="rotate(150 100 100)"/>'
           f'<circle cx="100" cy="100" r="13" fill="{colour}"/></g>'
           f'<text x="{lx + sz * 0.68:.1f}" y="{ly + sz * 0.21:.1f}" font-family="Geist" font-size="{sz * 0.58:.1f}" '
           f'letter-spacing="{-0.01 * sz:.2f}" fill="{colour}">'
           f'<tspan font-weight="600">Selvara</tspan><tspan font-weight="300">OS</tspan></text></svg>')
    with tempfile.TemporaryDirectory() as directory:
        source, target = Path(directory, "l.svg"), Path(directory, "l.png")
        source.write_text(svg)
        config = Path(directory, "fonts.conf")
        config.write_text(f'<fontconfig><dir>{fonts}</dir><cachedir>{directory}</cachedir></fontconfig>')
        subprocess.run(["rsvg-convert", "-w", str(W), "-h", str(H), "-o", str(target), str(source)],
                       check=True, env={"FONTCONFIG_FILE": str(config), "PATH": "/usr/bin:/bin"})
        with Image.open(target) as image:
            return image.convert("RGBA").getchannel("A")


def linear(value):
    value /= 255.0
    return value / 12.92 if value <= 0.04045 else ((value + 0.055) / 1.055) ** 2.4


def srgb(value):
    value = value * 12.92 if value <= 0.0031308 else 1.055 * value ** (1 / 2.4) - 0.055
    return int(round(max(0.0, min(1.0, value)) * 255))


# Where the pixels under the wordmark can be taken from the picture itself:
# the tree rings turned around their centre, the leaf slid along its edge.
# The exact angle or offset is searched, so that the shapes meet without a step.
RINGS_CENTRE = (3040, 1700)


def candidates(name):
    """The transforms to try: functions of a crop whose top left corner is
    at origin in the picture."""
    if name == "rings":
        for tenth in [a for a in range(-90, 91, 5) if abs(a) >= 30]:
            for cx in range(-60, 61, 30):
                for cy in range(-60, 61, 30):
                    centre = (RINGS_CENTRE[0] + cx, RINGS_CENTRE[1] + cy)
                    yield lambda im, origin, a=tenth / 10, c=centre: im.rotate(
                        a, center=(c[0] - origin[0], c[1] - origin[1]), resample=Image.BICUBIC)
    if name == "leaves":
        for dx in range(300, 901, 30):
            for dy in range(-520, -100, 6):
                yield lambda im, origin, x=dx, y=dy: im.transform(
                    im.size, Image.AFFINE, (1, 0, x, 0, 1, y), resample=Image.BICUBIC)


def twin(picture, name, alpha, box):
    """A copy of the picture whose shapes continue under the wordmark as the
    picture's own would, or None. Only the area around box is filled in."""
    # Far enough that everything a candidate brings into box is inside it.
    around = (0, max(0, box[1] - 700), min(W, box[2] + 1000), min(H, box[3] + 700))
    inner = (box[0] - around[0], box[1] - around[1], box[2] - around[0], box[3] - around[1])
    source, letters = picture.crop(around), alpha.crop(around)
    mask = mask_of(alpha, box)
    band = ImageChops.subtract(mask.filter(ImageFilter.MaxFilter(21)), mask)

    def edges(image):
        grey = image.convert("L")
        return ImageChops.subtract(grey, grey.filter(ImageFilter.GaussianBlur(8)), 1, 128)

    wanted = edges(picture.crop(box))
    best = None
    for move in candidates(name):
        # Never copy the wordmark onto itself.
        if ImageStat.Stat(ImageChops.multiply(move(letters, around).crop(inner), mask)).extrema[0][1] > 0:
            continue
        copy = move(source, around).crop(inner)
        score = ImageStat.Stat(ImageChops.difference(edges(copy), wanted), band).mean[0]
        if best is None or score < best[0]:
            best = (score, copy)
    if best is None:
        return None
    result = picture.copy()
    result.paste(best[1], box[:2])
    return result


def mask_of(alpha, box):
    """The pixels of box the wordmark covers, with a margin."""
    return alpha.crop(box).point(lambda a: 255 if a > 2 else 0).filter(ImageFilter.MaxFilter(15))


def diffuse(image, mask):
    """Interpolate the masked pixels of image from those around them."""
    mean = ImageStat.Stat(image, ImageChops.invert(mask)).mean
    work = Image.composite(Image.new("RGB", image.size, tuple(round(v) for v in mean)), image, mask)
    for radius, rounds in ((12, 150), (5, 100), (2, 80), (1, 40)):
        for _ in range(rounds):
            work = Image.composite(work.filter(ImageFilter.BoxBlur(radius)), image, mask)
    return work


def erase(picture, alpha, box, source=None):
    """Fill the pixels the wordmark covers. From source (seamless cloning:
    its shapes, lit like the surroundings) or else from the pixels around."""
    region = picture.crop(box)
    mask = mask_of(alpha, box)
    if source is not None:
        patch = source.crop(box)
        difference = ImageChops.subtract(region, patch, scale=1, offset=128)
        filled = ImageChops.add(patch, diffuse(difference, mask), scale=1, offset=-128)
    else:
        # The grain of the untouched band above the wordmark; an edge of a
        # shape in that band must not be copied down.
        height = box[3] - box[1]
        above = picture.crop((box[0], box[1] - height, box[2], box[1]))
        grain = ImageChops.subtract(above, above.filter(ImageFilter.GaussianBlur(3)), scale=1, offset=128)
        grain = grain.point(lambda v: max(125, min(131, v)))
        filled = ImageChops.add(diffuse(region, mask), grain, scale=1, offset=-128)
    picture.paste(Image.composite(filled, region, mask), box[:2])


def draw(picture, alpha, box, colour, opacity):
    target = [linear(int(colour[i:i + 2], 16)) for i in (1, 3, 5)]
    region = picture.crop(box)
    pixels, shape = region.load(), alpha.crop(box).load()
    for y in range(region.height):
        for x in range(region.width):
            weight = shape[x, y] / 255.0 * opacity
            if weight:
                pixels[x, y] = tuple(srgb(linear(pixels[x, y][c]) * (1 - weight) + target[c] * weight)
                                     for c in range(3))
    picture.paste(region, box[:2])


def main(argv):
    if len(argv) != 3:
        sys.stderr.write(__doc__)
        return 2
    wallpapers, fonts = Path(argv[1]), Path(argv[2]).resolve()
    old, new = logo_alpha(OLD_X, fonts), logo_alpha(NEW_X, fonts)
    old_box, new_box = (130, 960, 720, 1160), (130 + NEW_X - OLD_X, 960, 720 + NEW_X - OLD_X, 1160)
    for name in NAMES:
        for variant, (colour, opacity) in LOGO.items():
            (master,) = wallpapers.glob(f"*-{name}/contents/{variant}/{W}x{H}.jpg")
            with Image.open(master) as image:
                picture = image.convert("RGB")
            erase(picture, old, old_box, twin(picture, name, old, old_box))
            draw(picture, new, new_box, colour, opacity)
            picture.save(master, quality=95, subsampling=0, optimize=True)
            print("moved", master)

    # Grafite's wordmark is its own: paint it out as the greeter variants do
    # and lay the difference down again further right.
    spec = importlib.util.spec_from_file_location("backdrops", wallpapers.parent / "tools" / "greeter-backdrops.py")
    backdrops = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(backdrops)
    box = (280, 936, 1240, 1240)
    for variant in LOGO:
        for master in wallpapers.glob(f"*-grafite/contents/{variant}/{W}x{H}.png"):
            with Image.open(master) as image:
                picture = image.convert("RGB")
            clean = backdrops.fill(picture, box)
            before, after = picture.crop(box).load(), clean.crop(box).load()
            moved = (box[0] + GRAFITE_SHIFT, box[1], box[2] + GRAFITE_SHIFT, box[3])
            target = clean.crop(moved)
            pixels = target.load()
            for y in range(target.height):
                for x in range(target.width):
                    delta = [before[x, y][c] - after[x, y][c] for c in range(3)]
                    # Below this it is the background's own grain.
                    if max(map(abs, delta)) > 4:
                        pixels[x, y] = tuple(max(0, min(255, pixels[x, y][c] + delta[c])) for c in range(3))
            clean.paste(target, moved[:2])
            clean.save(master, optimize=True)
            print("moved", master)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
