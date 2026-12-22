#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Checks that our QML takes its look from the design tokens (ADR-0171).

Usage: consistency.py [REPO_ROOT]

Every colour and font size of our own components comes from
org.<id>.design (Tokens.qml), so the same thing looks the same everywhere.
This lint fails on literal values in our QML outside the design module,
which defines them:
  - colours: "#rgb", "#rrggbb", "#aarrggbb", Qt.rgba(), Qt.hsla(),
    Qt.hsva() and named colours other than "transparent";
  - font sizes: font.pixelSize or font.pointSize set to a number;
  - font families: font.family set to a quoted name (Tokens.font.family,
    .display and .mono, ADR-0180).
tests/lint/consistency-exceptions.txt lists the justified exceptions, one
per line: a path relative to the repository, a colon, a regular expression
the line must match, and the reason after "#".

The accent (ADR-0175) has two more rules:
  - our QML takes it from Tokens.color.accent, never from Kirigami's or the
    palette's highlight colour;
  - no file of our packages writes the accent or the brand colour by hand
    (as #RRGGBB or as "r, g, b"), nor the blues of other systems that an
    accent could be copied from: the values live in branding.env and reach
    the files as @DISTRO_COLOR_ACCENT@ and @DISTRO_COLOR_BRAND@. The
    accents offered to the user are listed once, in Tokens.accents.

Prints every finding and fails when there is one. What a lint cannot see
(spacing, our dialogs, our wording) is reviewed in the gallery.
"""

import re
import sys
from pathlib import Path

ROOT = Path(sys.argv[1] if len(sys.argv) > 1 else Path(__file__).resolve().parents[2])
SOURCES = [ROOT / "packages"]
# AssistantWindow.qml belongs to the deferred Assistant, which no release builds
# (BUILD_ASSISTANT, ADR-0894): checked again when it comes back.
SKIP_PARTS = {"debian", "upstream", "build", "obj-x86_64-linux-gnu", "AssistantWindow.qml"}
# The design module defines the tokens and the components built on them.
DESIGN = Path("packages/distro-design/src")

NAMED = ("white|black|red|green|blue|yellow|orange|gray|grey|cyan|magenta|"
         "purple|pink|brown|lightgray|lightgrey|darkgray|darkgrey")
CHECKS = [
    ("colour", re.compile(r'"#[0-9A-Fa-f]{3,8}"')),
    ("colour", re.compile(r"\bQt\.(rgba|hsla|hsva)\s*\(")),
    ("colour", re.compile(r'\b(color|Color)\s*:\s*"(' + NAMED + r')"', re.IGNORECASE)),
    ("font size", re.compile(r"\bfont\.(pixelSize|pointSize)\s*:\s*[0-9]")),
    ("font family", re.compile(r'\bfont\.family\s*:\s*"')),
]
COMMENT = re.compile(r"^\s*//")
HIGHLIGHT = re.compile(r"\b(Theme\.highlightColor|Theme\.focusColor|palette\.highlight)\b")
# Text files of our packages checked for hand-written accent colours.
TEXT_SUFFIXES = {".qml", ".cpp", ".h", ".py", ".sh", ".conf", ".desc", ".colors",
                 ".json", ".in", ".svg", ".desktop", ".txt", ".css", ".html"}
# Accent blues of other systems, never to be copied.
FOREIGN_ACCENTS = ["#0A84FF", "#007AFF"]


def branding_colours():
    values = {}
    for line in (ROOT / "branding.env").read_text().splitlines():
        match = re.match(r'(DISTRO_COLOR_(ACCENT|BRAND))="(#[0-9A-Fa-f]{6})"', line)
        if match:
            values[match.group(1)] = match.group(3)
    return values


def colour_patterns(hex_values):
    patterns = []
    for value in hex_values:
        r, g, b = (int(value[i:i + 2], 16) for i in (1, 3, 5))
        patterns.append(re.compile(re.escape(value), re.IGNORECASE))
        patterns.append(re.compile(rf"\b{r}\s*,\s*{g}\s*,\s*{b}\b"))
    return patterns


def load_exceptions():
    exceptions = []
    path = ROOT / "tests" / "lint" / "consistency-exceptions.txt"
    for number, line in enumerate(path.read_text().splitlines(), 1):
        rule = line.split("#", 1)[0].strip()
        if not rule:
            continue
        file, _, pattern = rule.partition(":")
        if not pattern or "#" not in line:
            sys.exit(f"{path}:{number}: an exception needs a path, a pattern and a reason")
        exceptions.append((file.strip(), re.compile(pattern.strip())))
    return exceptions


def excepted(relative, line, exceptions):
    return any(str(relative) == f and p.search(line) for f, p in exceptions)


def accent_findings(exceptions):
    findings = []
    patterns = colour_patterns(list(branding_colours().values()) + FOREIGN_ACCENTS)
    for file in sorted((ROOT / "packages").rglob("*")):
        relative = file.relative_to(ROOT)
        if not file.is_file() or file.suffix not in TEXT_SUFFIXES and file.name != "rules":
            continue
        if SKIP_PARTS.intersection(relative.parts[:-1]) and file.name != "rules":
            continue
        for number, line in enumerate(file.read_text(errors="replace").splitlines(), 1):
            if file.suffix == ".qml" and HIGHLIGHT.search(line) and not COMMENT.match(line) \
                    and not relative.is_relative_to(DESIGN):
                findings.append(f"{relative}:{number}: highlight colour instead of Tokens.color.accent: {line.strip()}")
            if any(p.search(line) for p in patterns) and not excepted(relative, line, exceptions):
                findings.append(f"{relative}:{number}: accent or brand colour written by hand: {line.strip()}")
    return findings


def main():
    exceptions = load_exceptions()
    findings = accent_findings(exceptions)
    for base in SOURCES:
        for file in sorted(base.rglob("*.qml")):
            relative = file.relative_to(ROOT)
            if SKIP_PARTS.intersection(relative.parts) or relative.is_relative_to(DESIGN):
                continue
            for number, line in enumerate(file.read_text(errors="replace").splitlines(), 1):
                if COMMENT.match(line):
                    continue
                for kind, pattern in CHECKS:
                    if not pattern.search(line):
                        continue
                    if excepted(relative, line, exceptions):
                        continue
                    findings.append(f"{relative}:{number}: literal {kind}: {line.strip()}")
    for finding in findings:
        print(finding)
    if findings:
        print(f"{len(findings)} literal values outside the design tokens")
        return 1
    print("every colour and font size comes from the design tokens")
    return 0


if __name__ == "__main__":
    sys.exit(main())
