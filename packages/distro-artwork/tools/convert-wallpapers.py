#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Build the installed wallpaper packages from the PNG masters.

Usage: convert-wallpapers.py SOURCE_DIR OUTPUT_DIR

SOURCE_DIR holds KDE wallpaper packages (metadata.json, contents/images/
and optionally contents/images_dark/) whose images are lossless PNG
masters. Each master is written as a high-quality JPEG at its own size and
at 1920x1080: the JPEGs look the same as the PNGs (quality 95, no chroma
subsampling) at a sixth of the size, and the smaller size saves memory on
1080p screens. JPEG masters (the photographs and the later sets, too big as
PNG for the repository) are the shipped images already and are copied
unchanged. Directories without a metadata.json (the tools) are skipped.
"""

import shutil
import sys
from pathlib import Path

from PIL import Image

EXTRA_SIZES = [(1920, 1080)]


def convert(master: Path, target_dir: Path) -> None:
    target_dir.mkdir(parents=True, exist_ok=True)
    with Image.open(master) as image:
        image = image.convert("RGB")
        sizes = [image.size] + [size for size in EXTRA_SIZES if size[0] < image.size[0]]
        for width, height in sizes:
            scaled = image if (width, height) == image.size else image.resize((width, height), Image.LANCZOS)
            scaled.save(target_dir / f"{width}x{height}.jpg", quality=95, subsampling=0, optimize=True)


def main(argv: list[str]) -> int:
    if len(argv) != 3:
        sys.stderr.write(__doc__)
        return 2
    source, output = Path(argv[1]), Path(argv[2])
    for package in sorted(path for path in source.iterdir() if (path / "metadata.json").is_file()):
        target = output / package.name
        target.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(package / "metadata.json", target / "metadata.json")
        for variant in ("images", "images_dark"):
            for master in sorted((package / "contents" / variant).glob("*.png")):
                convert(master, target / "contents" / variant)
            for master in sorted((package / "contents" / variant).glob("*.jpg")):
                (target / "contents" / variant).mkdir(parents=True, exist_ok=True)
                shutil.copyfile(master, target / "contents" / variant / master.name)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
