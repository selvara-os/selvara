#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Checks the pictures and logs that `run.sh shots` wrote (ADR-0474).

Usage: check-shots.py SHOTS_DIR [THEME LANG]...   (default: dark and light, en and de)

For each theme and language: the offer's window has the translated title,
check box and two buttons (read from the .po file, so a missing or wrong
translation fails), the body names the file and the app, and "Don't ask
again" is not offered yet in the older question; after the app was silenced the
older question comes instead of the offer; the picture is not empty, has a dark
or a light background as the theme says, and has the brand-green button
(offer) or the green Open button (older question). Exit status 0 when all agree.
"""

import os
import re
import sys

from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, "..", ".."))
PO = os.path.join(ROOT, "packages", "distro-shell", "po")
NAME = "SelvaraOS"

TITLE = "This app has a version made for @DISTRO_NAME@"
CHECK = "Don't ask again for this app"
INSTALL = "Install the @DISTRO_NAME@ version"
WINDOWS = "Use the Windows version anyway"
OLD_TITLE = "This is a Windows app. Open it?"


def translations(lang):
    """msgid -> msgstr of the shell catalogue (one-line strings)."""
    if lang == "en":
        return {}
    path = os.path.join(PO, lang, "@DISTRO_ID@-shell.po")
    result = {}
    msgid = None
    for line in open(path, encoding="utf-8"):
        m = re.match(r'^msgid "(.*)"$', line)
        if m:
            msgid = m.group(1).replace('\\"', '"')
            continue
        m = re.match(r'^msgstr "(.*)"$', line)
        if m and msgid is not None:
            result[msgid] = m.group(1).replace('\\"', '"')
            msgid = None
    return result


def texts(log, scene):
    return [line.split("TEXT ", 1)[1].strip() for line in open(log, encoding="utf-8") if line.startswith(scene + ": ") and "TEXT " in line]


def picture_stats(path):
    image = Image.open(path).convert("RGB")
    pixels = list(image.get_flattened_data()) if hasattr(image, "get_flattened_data") else list(image.getdata())
    luma = sum(0.299 * r + 0.587 * g + 0.114 * b for r, g, b in pixels) / len(pixels)
    green = sum(1 for r, g, b in pixels if g > 120 and g > r + 40 and g > b + 20)
    return image.size, luma, green / len(pixels)


def main():
    shots = sys.argv[1]
    pairs = [(sys.argv[i], sys.argv[i + 1]) for i in range(2, len(sys.argv) - 1, 2)] or [("dark", "en"), ("dark", "de"), ("light", "en"), ("light", "de")]
    errors = []
    for theme, lang in pairs:
        tr = translations(lang)
        want = lambda source: (tr.get(source, source) if lang != "en" else source).replace("@DISTRO_NAME@", NAME)  # noqa: E731
        log = os.path.join(shots, f"twins-log-{theme}-{lang}.txt")
        if not os.path.exists(log):
            errors.append(f"{theme} {lang}: no log")
            continue
        offer = texts(log, "offer")
        if lang != "en":
            for source in (TITLE, CHECK, INSTALL, WINDOWS):
                if source not in tr:
                    errors.append(f"{lang}: no translation of {source!r}")
        expected = [want(TITLE), want(CHECK), want(INSTALL), want(WINDOWS)]
        for text in expected:
            if text not in offer:
                errors.append(f"{theme} {lang}: the offer lacks {text!r} (has {offer})")
        body = [t for t in offer if "Firefox Setup 130.0.exe" in t and "Firefox" in t.replace("Firefox Setup 130.0.exe", "")]
        if len(body) != 1:
            errors.append(f"{theme} {lang}: the offer's text should name the file and the app, got {offer}")
        if lang != "en" and any(t in offer for t in (CHECK, INSTALL, WINDOWS, TITLE)):
            errors.append(f"{theme} {lang}: an English string is shown")
        dismissed = texts(log, "dismissed")
        if want(TITLE) in dismissed or want(CHECK) in dismissed or not dismissed:
            errors.append(f"{theme} {lang}: a silenced app still gets the offer (or nothing is shown): {dismissed}")
        if tr.get(OLD_TITLE, OLD_TITLE) not in dismissed:
            errors.append(f"{theme} {lang}: the older question does not follow ({dismissed})")
        for scene in ("offer", "dismissed"):
            path = os.path.join(shots, f"twins-{scene}-{theme}-{lang}-0.png")
            if not os.path.exists(path):
                errors.append(f"{theme} {lang}: no picture {path}")
                continue
            size, luma, green = picture_stats(path)
            if size[0] < 300 or size[1] < 200:
                errors.append(f"{path}: too small {size}")
            if theme == "dark" and luma > 110:
                errors.append(f"{path}: not dark (mean luminance {luma:.0f})")
            if theme == "light" and luma < 150:
                errors.append(f"{path}: not light (mean luminance {luma:.0f})")
            if green < 0.03:
                errors.append(f"{path}: no brand-green button ({green:.3f} of the pixels)")
    for error in errors:
        print("ERROR:", error, file=sys.stderr)
    if not errors:
        print(f"pictures: {len(pairs)} theme and language pairs agree")
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
