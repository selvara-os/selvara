#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Turns the raw window pictures of shots.sh into the pictures to look at.

Usage: compose.py SHOTS_DIR

raw-menu-*-N.png: the stand-in desktop (the window of MenuShot.qml), the
menu's own surface (opaque black where it is transparent: the grabbing
saves no alpha) and the click catcher. The menu is cut out along its
bounds, given the rounded corners of the panel (Tokens.radius.panel, 12)
and put where the harness placed it (x 60, y 40, under the button).
raw-page-*-N.png: the Settings window is the biggest one.
Files that are already composed are written again.
"""

import re
import sys
from pathlib import Path

from PIL import Image, ImageDraw

PANEL_X, PANEL_Y, RADIUS = 60, 40, 12


def raws(folder):
    groups = {}
    for path in sorted(folder.glob("raw-*.png")):
        match = re.fullmatch(r"raw-(.+)-(\d+)\.png", path.name)
        groups.setdefault(match.group(1), []).append(path)
    return groups


def compose_menu(paths, target):
    images = [Image.open(p).convert("RGB") for p in paths]
    desktop = next(i for i in images if i.size == (560, 420))
    popup = min((i for i in images if i is not desktop and i.size != (1366, 768)), key=lambda i: i.size[0] * i.size[1])
    box = popup.getbbox()
    panel = popup.crop(box)
    mask = Image.new("L", panel.size, 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, panel.size[0] - 1, panel.size[1] - 1), radius=RADIUS, fill=255)
    desktop = desktop.copy()
    desktop.paste(panel, (PANEL_X, PANEL_Y), mask)
    desktop.save(target)


def compose_page(paths, target):
    images = [Image.open(p).convert("RGB") for p in paths]
    max(images, key=lambda i: i.size[0] * i.size[1]).save(target)


def main():
    folder = Path(sys.argv[1])
    for name, paths in raws(folder).items():
        target = folder / (name + ".png")
        if name.startswith("menu"):
            compose_menu(paths, target)
        else:
            compose_page(paths, target)
        print(target)


main()
