#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Static guard for the glass of the shell's surfaces in Panorama.

The glass of the bar, dock, taskbar and Island turned clear when Panorama
faded those surfaces out while it opened and back in while it closed, and
because the glass drawn behind them sampled Panorama's own backdrop. This
fails when either comes back. tests/vm/test-panorama-glass.sh checks the
pixels in a running session.
"""

import re
import sys
from pathlib import Path

SCREEN = Path(__file__).resolve().parents[2] / "packages/distro-panorama/effect/contents/ui/PanoramaScreen.qml"
# The one case in which a surface may not be fully shown: a dock that a
# full-screen window covered on the desktop.
OPACITY = "surface.dock && screenView.coveredByFullScreen ? screenView.shown : 1"


def block(text, start):
    """The braced block that opens at or after start."""
    depth = 0
    for index in range(text.index("{", start), len(text)):
        if text[index] == "{":
            depth += 1
        elif text[index] == "}":
            depth -= 1
            if depth == 0:
                return text[start:index + 1]
    raise ValueError("unbalanced braces")


def main():
    text = re.sub(r"//[^\n]*", "", SCREEN.read_text())
    surfaces = [found for found in (block(text, m.start()) for m in re.finditer(r"\bRepeater\s*\{", text))
                if "WindowFilterModel.Dock" in found]
    if len(surfaces) != 1:
        print(f"{SCREEN}: expected one Repeater over the Dock windows, found {len(surfaces)}")
        return 1
    delegate = surfaces[0]
    errors = []
    if "WindowFilterModel.Notification" not in delegate:
        errors.append("the Island and the banners (Notification windows) are not drawn")
    opacities = [value.strip() for value in re.findall(r"\bopacity\s*:\s*([^\n]+)", delegate)]
    if opacities != [OPACITY]:
        errors.append(f"the shell's surfaces must not fade: expected only 'opacity: {OPACITY}', found {opacities}")
    if re.search(r"\.progress\b", delegate):
        errors.append("nothing of the shell's surfaces may follow Panorama's progress")
    sources = re.findall(r"\bsourceItem\s*:\s*(\w+)", delegate)
    if sorted(sources) != ["thumbnail", "wallpaper"]:
        errors.append(f"the glass must blur the desktop's wallpaper, cut by the surface: found sourceItem {sources}")
    if "WindowThumbnail" not in delegate or "maskSource: shape" not in delegate:
        errors.append("the surface or the shape of its glass is missing")
    for error in errors:
        print(f"{SCREEN}: {error}")
    if not errors:
        print("Panorama glass: the shell's surfaces keep full opacity and their glass")
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
