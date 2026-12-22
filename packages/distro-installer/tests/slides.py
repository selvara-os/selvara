#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Checks the installer slideshow (branding/slides.js).

Usage: slides.py [BRANDING] [BANNED_WORDS]

Fails when a slide has no picture, a picture is no slide's, a picture is not
a 1280x720 JPEG of reasonable size, a title or line is missing in a
language, or (with BANNED_WORDS, tests/lint/banned-words.txt) a text uses
system jargon.
"""

import json
import re
import struct
import sys
from pathlib import Path

LANGUAGES = ("en", "it", "fr", "de", "es", "nl")
SIZE = (1280, 720)
MAX_BYTES = 200 * 1024


def jpeg_size(data):
    if data[:2] != b"\xff\xd8":
        return None
    place = 2
    while place + 9 < len(data) and data[place] == 0xff:
        marker, length = data[place + 1], struct.unpack(">H", data[place + 2:place + 4])[0]
        if marker in (0xc0, 0xc1, 0xc2):
            height, width = struct.unpack(">HH", data[place + 5:place + 9])
            return width, height
        place += 2 + length
    return None


def check(branding, banned=None):
    findings = []
    source = (branding / "slides.js").read_text(encoding="utf-8")
    slides = json.loads(source[source.index("var slides =") + len("var slides ="):])
    words = []
    if banned:
        words = [w.strip() for w in banned.read_text(encoding="utf-8").splitlines()
                 if w.strip() and not w.startswith("#")]
    if not slides:
        findings.append("there are no slides")
    ids = [slide["id"] for slide in slides]
    if len(ids) != len(set(ids)):
        findings.append("an id is used twice")
    for slide in slides:
        picture = branding / "slides" / (slide["id"] + ".jpg")
        if not picture.is_file():
            findings.append(f"{slide['id']}: the picture slides/{picture.name} is missing")
        else:
            data = picture.read_bytes()
            if jpeg_size(data) != SIZE:
                findings.append(f"{slide['id']}: the picture is not a {SIZE[0]}x{SIZE[1]} JPEG")
            if len(data) > MAX_BYTES:
                findings.append(f"{slide['id']}: the picture is larger than {MAX_BYTES // 1024} KB")
        for field in ("title", "line"):
            for language in LANGUAGES:
                text = slide.get(field, {}).get(language, "").strip()
                if not text:
                    findings.append(f"{slide['id']}: no {field} in {language}")
                for word in words:
                    if re.search(r"(?<![\w-])" + re.escape(word) + r"(?![\w-])", text, re.IGNORECASE):
                        findings.append(f"{slide['id']} {field} [{language}]: jargon word \"{word}\"")
    for picture in sorted((branding / "slides").iterdir()):
        if picture.stem not in ids or picture.suffix != ".jpg":
            findings.append(f"slides/{picture.name} belongs to no slide")
    return slides, findings


def main(argv):
    here = Path(__file__).resolve().parent
    branding = Path(argv[0]) if argv else here.parent / "branding"
    slides, findings = check(branding, Path(argv[1]) if len(argv) > 1 else None)
    for finding in findings:
        print(finding)
    if findings:
        return 1
    print(f"the slideshow is complete: {len(slides)} slides")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
