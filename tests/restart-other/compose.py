#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Turns the raw window pictures of shots.sh into the pictures to look at.

Usage: compose.py RAW_DIR SHOTS_DIR

shell-*: the stand-in desktop (the brightest window of the screen's size),
and the popup's own surface (the smallest window; opaque black where it is
transparent: the grabbing saves no alpha). The panel is cut out of the
surface along the place the popup printed ("PANEL x y width height
surfaceX surfaceY" in the run's .txt), given the panel's rounded corners
(Tokens.radius.panel, 12) and put where the shell puts it.
greeter-*: one window, copied. The places the login screen test clicks
("CLICK name x y") are collected into greeter-clicks.txt.
"""

import re
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageStat

RADIUS = 12


def raws(folder):
    groups = {}
    for path in sorted(folder.glob("*.png")):
        match = re.fullmatch(r"(.+)-(\d+)\.png", path.name)
        if match:
            groups.setdefault(match.group(1), []).append(path)
    return groups


def compose_shell(name, paths, raw, target):
    report = (raw / (name + ".txt")).read_text(errors="replace")
    panels = re.findall(r"PANEL ([\d.]+) ([\d.]+) ([\d.]+) ([\d.]+) ([\d.-]+) ([\d.-]+)", report)
    if not panels:
        raise SystemExit("%s: the popup did not say where it is" % name)
    x, y, width, height, sx, sy = (round(float(v)) for v in panels[-1])
    images = [Image.open(p).convert("RGB") for p in paths]
    screens = [i for i in images if i.size == (1366, 768)]
    desktop = max(screens, key=lambda i: sum(ImageStat.Stat(i).mean))
    popup = min((i for i in images if i.size != (1366, 768)), key=lambda i: i.size[0] * i.size[1])
    panel = popup.crop((x - sx, y - sy, x - sx + width, y - sy + height))
    mask = Image.new("L", panel.size, 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, width - 1, height - 1), RADIUS, fill=255)
    out = desktop.copy()
    out.paste(panel, (x, y), mask)
    # The interesting part: the panel with a margin.
    margin = 40
    box = (max(0, x - margin), max(0, y - margin - (32 if y < 80 else 0)),
           min(out.width, x + width + margin), min(out.height, y + height + margin))
    out.crop(box).save(target / (name + ".png"))


def main(argv):
    raw, target = Path(argv[1]), Path(argv[2])
    target.mkdir(parents=True, exist_ok=True)
    clicks = []
    for name, paths in raws(raw).items():
        if name.startswith("shell-"):
            compose_shell(name, paths, raw, target)
        elif name.startswith("greeter"):
            Image.open(paths[0]).convert("RGB").save(target / (name + ".png"))
            text = (raw / (name + ".txt")).read_text(errors="replace")
            for match in re.finditer(r"CLICK (\w+) (\d+) (\d+)", text):
                clicks.append("%s %s %s %s" % (name, match.group(1), match.group(2), match.group(3)))
            if "NO-BUTTON" in text:
                clicks.append("%s no-button" % name)
        print("composed %s" % name)
    (target / "greeter-clicks.txt").write_text("\n".join(clicks) + "\n")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
