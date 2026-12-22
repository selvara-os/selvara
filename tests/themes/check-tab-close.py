#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""The close mark of a tab is visible on the tab, in both themes (visual
review of 15 Nov, item 57).

Usage: check-tab-close.py [KVANTUM_THEME_SCRIPT]

Generates the widget style the way the artwork build does and compares, for
the current tab (state "toggled") and the tab under the pointer or pressed,
the colour of the close mark with the colour of the tab's own fill: at least
3:1, the WCAG minimum for the parts of a control (1.4.11). On the dark theme
the mark used to be the dark colour meant for text on the accent, on a dark
tab.
"""
import re
import subprocess
import sys
import tempfile
from pathlib import Path

root = Path(__file__).resolve().parents[2]
script = Path(sys.argv[1]) if len(sys.argv) > 1 else root / "packages/distro-artwork/tools/kvantum-theme.py"


def luminance(colour):
    channels = [int(colour[i:i + 2], 16) / 255 for i in (1, 3, 5)]
    lin = [c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4 for c in channels]
    return 0.2126 * lin[0] + 0.7152 * lin[1] + 0.0722 * lin[2]


def contrast(a, b):
    la, lb = sorted((luminance(a), luminance(b)), reverse=True)
    return (la + 0.05) / (lb + 0.05)


def group(svg, name):
    match = re.search(r'<g id="%s"[^>]*>(.*?)</g>' % re.escape(name), svg, re.S)
    return match.group(1) if match else ""


failures = []
with tempfile.TemporaryDirectory() as out:
    subprocess.run([sys.executable, str(script), "Test", "#34C58A", out], check=True)
    for variant, base in (("dark", "Test-dark"), ("light", "Test")):
        svg = (Path(out) / base / f"{base}.svg").read_text(encoding="utf-8")
        for state in ("toggled", "focused", "pressed"):
            mark = re.search(r'stroke="(#[0-9A-Fa-f]{6})"', group(svg, f"tab-close-{state}"))
            fills = re.findall(r'<rect[^>]*fill="(#[0-9A-Fa-f]{6})"(?![^>]*fill-opacity="0")[^>]*/>', group(svg, f"tab-{state}"))
            if not mark or not fills:
                failures.append(f"{variant} {state}: no close mark or no tab fill found")
                continue
            ratio = contrast(mark.group(1), fills[-1])
            line = f"{variant:5} {state:8} mark {mark.group(1)} on {fills[-1]}: {ratio:.2f}:1"
            print(("ok   " if ratio >= 3.0 else "FAIL ") + line)
            if ratio < 3.0:
                failures.append(line)
sys.exit(1 if failures else 0)
