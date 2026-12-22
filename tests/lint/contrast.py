#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Checks the contrast of the design tokens against WCAG AA
(docs/beta1-spec.md 2.4 and 15): every text colour on every ground it is
drawn on, in the light and the dark theme, with each of the accents.

Usage: contrast.py [REPO_ROOT]

Text needs 4.5:1, focus rings and icons in colour 3:1. A colour with
transparency is first laid over the ground it sits on. Prints every pair
it checks with its ratio, and exits with 1 when one is under its minimum.
The glass is not in this check: its opacity is raised at run time until
body text reaches 4.5:1 over what is behind it (Tokens.contrastFloor).
"""

import re
import sys
from pathlib import Path

ROOT = Path(sys.argv[1]).resolve() if len(sys.argv) > 1 else Path(__file__).resolve().parents[2]
TOKENS = ROOT / "packages/distro-design/src/Tokens.qml"
DECORATION = ROOT / "packages/distro-decoration/tools/dot-buttons.py"
BRANDING = ROOT / "branding.env"


def branding():
    values = {}
    for line in BRANDING.read_text(encoding="utf-8").splitlines():
        match = re.match(r'^(\w+)="?([^"]*)"?$', line.strip())
        if match:
            values[match.group(1)] = match.group(2)
    return values


def hex_colour(text):
    text = text.lstrip("#")
    return tuple(int(text[i:i + 2], 16) / 255 for i in (0, 2, 4)) + (1.0,)


def evaluate(expression, known):
    """A colour expression of Tokens.qml: "#rrggbb", Qt.alpha(...),
    Qt.rgba(...), Qt.darker(...), or another token's name."""
    expression = expression.strip()
    match = re.fullmatch(r'"(#[0-9A-Fa-f]{6})"', expression)
    if match:
        return hex_colour(match.group(1))
    match = re.fullmatch(r'Qt\.alpha\((.+),\s*([\d.]+)\)', expression)
    if match:
        r, g, b, _ = evaluate(match.group(1), known)
        return (r, g, b, float(match.group(2)))
    match = re.fullmatch(r'Qt\.rgba\(([\d.]+),\s*([\d.]+),\s*([\d.]+),\s*([\d.]+)\)', expression)
    if match:
        return tuple(float(match.group(i)) for i in range(1, 5))
    match = re.fullmatch(r'Qt\.darker\((.+),\s*([\d.]+)\)', expression)
    if match:
        return darker(evaluate(match.group(1), known), float(match.group(2)))
    if expression in known:
        return known[expression]
    raise ValueError(f"cannot read the colour {expression!r}")


def darker(colour, factor):
    """Qt.darker: the HSV value divided by the factor."""
    r, g, b, a = colour
    value = max(r, g, b)
    if value == 0:
        return colour
    scale = (value / factor) / value
    return (r * scale, g * scale, b * scale, a)


def tokens(dark, accent):
    """The colour tokens of one theme."""
    text = TOKENS.read_text(encoding="utf-8")
    known = {"accent": hex_colour(accent)}
    for match in re.finditer(r"readonly property color (\w+):\s*(.+)$", text, re.MULTILINE):
        name, value = match.group(1), match.group(2).strip()
        # Numbers chosen by theme inside an expression.
        value = re.sub(r"tokens\.dark \? ([\d.]+) : ([\d.]+)", lambda m: m.group(1) if dark else m.group(2), value)
        ternary = re.fullmatch(r"tokens\.dark \? (.+?) : (.+)", value)
        if ternary:
            value = ternary.group(1) if dark else ternary.group(2)
        try:
            known[name] = evaluate(value, known)
        except ValueError:
            continue
    return known


def over(top, ground):
    """top laid over an opaque ground."""
    a = top[3]
    return tuple(top[i] * a + ground[i] * (1 - a) for i in range(3)) + (1.0,)


def luminance(colour):
    def channel(c):
        return c / 12.92 if c <= 0.03928 else ((c + 0.055) / 1.055) ** 2.4
    r, g, b = (channel(c) for c in colour[:3])
    return 0.2126 * r + 0.7152 * g + 0.0722 * b


def ratio(a, b):
    la, lb = luminance(a), luminance(b)
    return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)


def text_on(background):
    """Tokens.textOn: dark solid text where it reaches 4.5:1, else white."""
    dark = hex_colour("#0B1F18")
    return dark if ratio(dark, background) >= 4.5 else hex_colour("#FFFFFF")


def decoration_colour(text):
    """A colour of the decoration's theme.conf: R,G,B[,A] or #RRGGBB."""
    if text.startswith("#"):
        return hex_colour(text)
    values = [int(v) for v in text.split(",")]
    alpha = values[3] / 255 if len(values) > 3 else 1.0
    return tuple(v / 255 for v in values[:3]) + (alpha,)


def decoration_themes():
    """The colours of the window decoration (dot-buttons.py THEMES), read
    without running the generator."""
    text = DECORATION.read_text(encoding="utf-8")
    block = text[text.index("THEMES = {"):text.index("\n}\n", text.index("THEMES = {"))]
    themes = {}
    for variant in ("Dark", "Light"):
        part = block[block.index(f'"{variant}"'):]
        part = part[:part.index("},")]
        themes[variant] = dict(re.findall(r'"(\w+)": "([^"]+)"', part))
    return themes


def main():
    accents = re.search(r'readonly property var accents: \[(.+)\]', TOKENS.read_text(encoding="utf-8")).group(1)
    brand = branding()
    accents = [a.strip().strip('"').replace("@DISTRO_COLOR_ACCENT@", brand.get("DISTRO_COLOR_ACCENT", "#2FAE85"))
               for a in accents.split(",")]
    failures = 0
    checked = 0

    def need(label, foreground, ground, minimum):
        nonlocal failures, checked
        value = ratio(over(foreground, ground), ground)
        checked += 1
        status = "ok" if value >= minimum else "FAIL"
        if value < minimum:
            failures += 1
        print(f"{status:4s} {value:5.2f}:1 (needs {minimum}) {label}")

    for dark in (False, True):
        theme = "dark" if dark else "light"
        t = tokens(dark, accents[0])
        grounds = {"background": t["background"], "surface1": t["surface1"], "surface2": t["surface2"]}
        # Controls are drawn over the grounds.
        for state in ("control", "controlHover", "controlPressed"):
            grounds[f"{state} on surface1"] = over(t[state], t["surface1"])
        for ground_name, ground in grounds.items():
            need(f"{theme}: text on {ground_name}", t["text"], ground, 4.5)
            need(f"{theme}: textSecondary on {ground_name}", t["textSecondary"], ground, 4.5)
        for ground_name in ("background", "surface1"):
            need(f"{theme}: destructiveText on {ground_name}", t["destructiveText"], grounds[ground_name], 4.5)
            need(f"{theme}: success (icons, status) on {ground_name}", t["success"], grounds[ground_name], 3.0)
            need(f"{theme}: warning (icons, status) on {ground_name}", t["warning"], grounds[ground_name], 3.0)
        need(f"{theme}: textOnDestructive on destructive", t["textOnDestructive"], t["destructive"], 4.5)
        for accent in accents:
            a = tokens(dark, accent)
            need(f"{theme}: textOnAccent on accent {accent}", text_on(a["accent"]), a["accent"], 4.5)
            for ground_name in ("background", "surface1"):
                ground = grounds[ground_name]
                need(f"{theme}: text on the selection of {accent} over {ground_name}", a["text"],
                     over(a["selectionTint"], ground), 4.5)
                need(f"{theme}: focus ring of {accent} on {ground_name}", a["focusRing"], ground, 3.0)
    # The window buttons (docs/features/window-controls.md): symbols, 3:1,
    # on the title bar laid over the theme's background. The title bar is
    # glass; this is the ground it shows over a window or the desktop.
    for variant, colours in decoration_themes().items():
        dark = variant == "Dark"
        t = tokens(dark, accents[0])
        theme = variant.lower()
        for state, header, text in (("active", "Header", "Text"), ("inactive", "HeaderInactive", "TextInactive")):
            ground = over(decoration_colour(colours[header]), t["background"])
            need(f"{theme}: window buttons at rest ({state}) on the title bar", decoration_colour(colours[text]), ground, 3.0)
            for key in ("Close", "Minimize", "Maximize"):
                need(f"{theme}: window button {key.lower()} lit ({state}) on the title bar",
                     decoration_colour(colours[key]), ground, 3.0)
    print(f"{checked} pairs checked, {failures} under WCAG AA")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
