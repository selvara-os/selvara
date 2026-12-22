#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Checks of the polish of Selvara Files on a built package (visual review
of 15 Nov, items 26 to 34 and 56), with no screen: each case runs
tests/files/shots.sh (offscreen, in a throw-away overlay of the system image)
and reads the log lines of tests/gpu/grab-windows.cpp and the picture.

Usage: check.py [DEBS_DIR]     DEBS_DIR defaults to out/packages/dolphin

Run it on the package built before the patches (an old build) to see the
checks fail, and on the new one to see them pass. The wrapping of file names
and the size words have their own checks: test-helpers.sh. Exit status 1 when
a check fails."""

import os
import re
import subprocess
import sys
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
SHOTS = ROOT / "out" / "beta1" / "shots" / "polish" / "files"
DEBS = Path(sys.argv[1]).resolve() if len(sys.argv) > 1 else ROOT / "out" / "packages" / "dolphin"
failures = 0


def run(name, folder, theme="dark", **env):
    """Runs one case; returns the log text and the picture."""
    full = dict(os.environ, FILES_DEBS=str(DEBS), **env)
    result = subprocess.run([str(ROOT / "tests/files/shots.sh"), theme, name, folder], env=full, capture_output=True, text=True, check=False)
    log = result.stdout + result.stderr
    picture = SHOTS / f"{name}-{theme}.png"
    return log, Image.open(picture).convert("RGB") if picture.exists() else None


def check(what, ok, detail=""):
    global failures
    failures += not ok
    print(f"{'PASS' if ok else 'FAIL'}: {what}{' (' + detail + ')' if detail else ''}")


def button(log, text):
    """(popupMode, hasMenu, height) of the tool button with that text."""
    for line in log.splitlines():
        m = re.search(r'WIDGET QToolButton "" at \d+,\d+ (\d+)x(\d+) popupMode=(\d) hasMenu=(\d) text="([^"]*)"', line)
        if m and m.group(5).replace("&", "") == text:
            return int(m.group(3)), int(m.group(4)), int(m.group(2))
    return None


def frame_around(picture, box):
    """True when a thin frame is drawn in the box: a column over the full
    height of the label's band that differs from the ground (text strokes
    never do)."""
    x0, y0, x1, y1 = box
    ground = picture.getpixel((x0 - 6, y0 - 6))
    for x in range(x0, x1):
        rows = sum(1 for y in range(y0, y1) if sum(abs(a - b) for a, b in zip(picture.getpixel((x, y)), ground)) > 40)
        if rows >= (y1 - y0) * 0.9:
            return True
    return False


# Not checked here: that the focus frame shows after a key press. The
# keys of GRAB_KEYS do not reach Dolphin's graphics view in a window that was
# never active (no screen); that case is looked at on the real screen.
# 26 title, 29 focus frame, 31 sizes, 32 free space, 33 breadcrumb, 56 arrows
log, picture = run("check-pictures", "Pictures")
check("26 the window title is the folder's name", 'TITLE "Pictures"' in log and 'DISPLAYNAME ""' in log)
check("56 back has no separate menu arrow", button(log, "Back") is not None and button(log, "Back")[1] == 0)
check("56 forward has no separate menu arrow", button(log, "Forward") is not None and button(log, "Forward")[1] == 0)
view = button(log, "Change View Mode")
check("56 the view button has no separate arrow", view is not None and view[0] != 1, str(view))
check("33 no arrow button before the first folder", "KUrlNavigatorDropDownButton" not in log)
sizes = re.search(r'KSqueezedTextLabel "" at [\d,]+ \d+x\d+ text="(\d+ files? \([^)]*\))"', log)
check("31 sizes in KB, MB, GB", bool(sizes) and re.search(r"\((?:[\d.]+ (?:KB|MB|GB|TB)|\d+ bytes?)\)", sizes.group(1)) is not None, sizes.group(1) if sizes else "no label")
free = button(log, "free") or next((button(log, t) for t in re.findall(r'text="([^"]* free)"', log)), None)
check("32 the free space text is shown, not squeezed to a bar", free is not None and free[2] >= 16, str(free))
check("29 no focus frame on the first item of a folder just opened", picture is not None and not frame_around(picture, (283, 128, 389, 146)))

log, _ = run("check-hold", "Pictures", HOLD="Change View Mode")
check("56 the view menu opens", re.search(r'HOLD "Change View Mode" opened [1-9]', log) is not None)

# 27: a user whose sidebar was saved before the user folders were added
log, _ = run("check-places", "Pictures", PLACES="old")
places = re.search(r"places: (.*)", log)
titles = places.group(1).split(",") if places else []
want = ["Home", "Desktop", "Documents", "Downloads", "Pictures", "Music"]
check("27 Desktop, Documents, Downloads, Pictures, Music follow Home", titles[: len(want)] == want, ",".join(titles))
check("27 the user's own place and the Trash are kept", "My projects" in titles and "Trash" in titles)

log, picture = run("check-documents", "Documents")
label = re.search(r'text="(1 folder, \d+ files? \([^)]*\))"', log)
check("31 small sizes read bytes", bool(label) and "bytes" in label.group(1), label.group(1) if label else "no label")
# 34: the drawing of this checkout (the image is not rebuilt here): the page of a text file is a full slate page, not a white one: the
# icon of "Meeting notes.txt" is drawn at about x 670-775, y 62-125.
if picture is not None:
    r, g, b = picture.getpixel((716, 80))
    check("34 the text file icon is not a pale page", max(r, g, b) < 200, f"{r},{g},{b}")

print(f"{failures} failures")
sys.exit(1 if failures else 0)
