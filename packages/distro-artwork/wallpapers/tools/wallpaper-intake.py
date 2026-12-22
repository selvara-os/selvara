#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Turn the wallpaper masters into the shipped 3840x2160 JPEGs.

Usage: wallpaper-intake.py INTAKE_DIR WALLPAPERS_DIR

INTAKE_DIR is the folder with wp12/, resonance/, davide/, photos/ and 3d/.
Not run by the package build: the masters are far too big for the
repository, only the JPEGs this writes are committed. Davide's own JPEGs
are copied unchanged. Everything else is cropped to 16:9 around the centre,
resized to 3840x2160 with Lanczos and saved as JPEG at quality 96 without
chroma subsampling; the photographs, whose detail hides it, at quality 86
with the usual 4:2:0 subsampling to stay near 2 MB.
"""

import shutil
import sys
from pathlib import Path

from PIL import Image

SIZE = (3840, 2160)
QUALITY = 96
PHOTO_QUALITY = 86

# package id -> (light master, dark master or None); paths relative to INTAKE_DIR
PACKAGES = {
    "fold-graphite": ("wp12/WP12-LM.png", "wp12/WP12-DM.png"),
    "fold-blue": ("wp12/WP12-LM-blue.png", "wp12/WP12-DM-blue.png"),
    "fold-green": ("wp12/WP12-LM-green.png", "wp12/WP12-DM-green.png"),
    "fold-orange": ("wp12/WP12-LM-orange.png", "wp12/WP12-DM-orange.png"),
    "fold-purple": ("wp12/WP12-LM-purple.png", "wp12/WP12-DM-purple.png"),
    "ribbon-tungsten": ("resonance/Resonance Tungsten 3.png", "resonance/Resonance Tungsten 1.png"),
    "ribbon-tungsten-2": ("resonance/Resonance Tungsten 2.png", None),
    "ribbon-xenon": ("resonance/Resonance Xenon 2.png", "resonance/Resonance Xenon 1.png"),
    "ribbon-xenon-3": ("resonance/Resonance Xenon 3.png", None),
    "ribbon-pinctada-1": ("resonance/Resonance Pinctada 1.png", None),
    "ribbon-pinctada-2": ("resonance/Resonance Pinctada 2.png", None),
    "ribbon-pinctada-3": ("resonance/Resonance Pinctada 3.png", None),
    "foresta": ("davide/light/01_forest.jpg", "davide/dark/01_forest.jpg"),
    "luna": ("davide/light/02_sun_forest.jpg", "davide/dark/02_moon_forest.jpg"),
    "montagne": ("davide/light/03_mountains.jpg", "davide/dark/03_mountains.jpg"),
    "lago": ("davide/light/04_lake.jpg", "davide/dark/04_lake.jpg"),
    "velo": ("davide/light/05_abstract.jpg", "davide/dark/05_abstract.jpg"),
    "bruma": ("photos/dejan-zakic-rr2EF3J5F2Y-unsplash.jpg", None),
    "sentiero": ("photos/john-towner-3Kv48NS4WUU-unsplash.jpg", None),
    "valle": ("photos/marita-kavelashvili-ugnrXk1129g-unsplash.jpg", None),
    "torrente": ("photos/pine-watt-2Hzmz15wGik-unsplash.jpg", None),
    "radura": ("photos/rafi-ahamed-AnRWq5V3gI8-unsplash.jpg", None),
    "orizzonte": ("photos/roberto-shumski-oYEGPZebzGw-unsplash.jpg", None),
}
for _name in ("arcs", "fern", "hills", "leaves", "pebbles", "rings", "rosette"):
    PACKAGES[_name] = (f"3d/selvara-{_name}-light.png", f"3d/selvara-{_name}-dark.png")


def convert(master: Path, target: Path) -> None:
    target.parent.mkdir(parents=True, exist_ok=True)
    with Image.open(master) as image:
        if master.suffix == ".jpg" and image.size == SIZE and master.parts[-3] == "davide":
            shutil.copyfile(master, target)
            return
        image = image.convert("RGB")
        width, height = image.size
        crop_height = round(width * 9 / 16)
        if crop_height <= height:
            top = (height - crop_height) // 2
            box = (0, top, width, top + crop_height)
        else:
            crop_width = round(height * 16 / 9)
            left = (width - crop_width) // 2
            box = (left, 0, left + crop_width, height)
        picture = image.crop(box)
        if picture.size != SIZE:
            picture = picture.resize(SIZE, Image.LANCZOS)
        if master.parts[-2] == "photos":
            picture.save(target, quality=PHOTO_QUALITY, subsampling=2, optimize=True, progressive=True)
        else:
            picture.save(target, quality=QUALITY, subsampling=0, optimize=True)


def main(argv: list[str]) -> int:
    if len(argv) != 3:
        sys.stderr.write(__doc__)
        return 2
    intake, output = Path(argv[1]), Path(argv[2])
    for name, (light, dark) in PACKAGES.items():
        contents = output / f"@DISTRO_ID@-{name}" / "contents"
        convert(intake / light, contents / "images" / "3840x2160.jpg")
        if dark:
            convert(intake / dark, contents / "images_dark" / "3840x2160.jpg")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
