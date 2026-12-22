#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Write the previews of a look-and-feel package from a wallpaper image.

Usage: lookandfeel-previews.py WALLPAPER_IMAGE PACKAGE_DIR

System Settings shows contents/previews/preview.png in its grid and
contents/previews/fullscreenpreview.jpg when the preview is opened.
"""

import sys
from pathlib import Path

from PIL import Image


def main(argv: list[str]) -> int:
    if len(argv) != 3:
        sys.stderr.write(__doc__)
        return 2
    previews = Path(argv[2]) / "contents" / "previews"
    previews.mkdir(parents=True, exist_ok=True)
    with Image.open(argv[1]) as image:
        image = image.convert("RGB")
        image.resize((1920, 1080), Image.LANCZOS).save(previews / "fullscreenpreview.jpg", quality=90)
        image.resize((480, 270), Image.LANCZOS).save(previews / "preview.png", optimize=True)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
