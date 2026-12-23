#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Generate the dot-matrix window buttons of the @DISTRO_NAME@ decoration.

Usage: dot-buttons.py OUTPUT_DIR [--misalign]

Writes OUTPUT_DIR/buttons/<symbol>@<scale>.svg for the symbols close,
minimize, maximize and restore at every scale from 1.00 to 3.00 in steps
of 0.05, OUTPUT_DIR/theme.conf with the colours and the frame geometry the
decoration reads, and the window shadows shadow-<variant>-<state>.png
(Pillow).

Each symbol is a set of round dots on a 5 by 5 grid. Every SVG is drawn in
the device pixels of its scale: the distance between dots (the pitch) and
the dot diameter are whole pixels, so each dot fills a whole-pixel square
and the decoration only has to put the picture on a whole pixel. The four
scales of the design have their own values (DESIGNED); the others follow
the same rule.

--misalign moves every dot by half a device pixel. It exists only so the
alignment test can show that it fails on a misaligned grid.
"""

import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter

GRID = 5

# The dots of each symbol as (column, row) on the grid, row 0 at the top.
SYMBOLS = {
    # An X: the two diagonals.
    "close": [(i, i) for i in range(GRID)] + [(GRID - 1 - i, i) for i in range(GRID) if GRID - 1 - i != i],
    # A minus: the middle row.
    "minimize": [(i, GRID // 2) for i in range(GRID)],
    # Two corners pointing away from each other on the diagonal, top left
    # and bottom right ("<>" turned by 45 degrees).
    "maximize": [(0, 0), (1, 0), (2, 0), (0, 1), (0, 2),
                 (4, 4), (3, 4), (2, 4), (4, 3), (4, 2)],
    # The same corners pointing towards each other: the window is
    # maximised and the button restores it.
    "restore": [(1, 1), (0, 1), (1, 0),
                (3, 3), (4, 3), (3, 4)],
}

# Device pixels at the scales of the design: (pitch, dot diameter).
DESIGNED = {
    1.00: (3, 2),
    1.25: (4, 3),
    1.50: (5, 3),
    2.00: (6, 4),
}

SCALES = [round(1.0 + 0.05 * i, 2) for i in range(41)]

# Logical pixels of the frame, the values of the Aurorae themes it
# replaces (ADR-0133, docs/beta1-spec.md 6.7).
GEOMETRY = {
    "TitleHeight": 28,
    "Radius": 12,
    "Border": 1,
    "ButtonWidth": 22,
    "EdgeMargin": 8,
    "TitleSpacer": 10,
    "ShadowSide": 24,
    "ShadowTop": 16,
    "ShadowBottom": 32,
    "ShadowOffset": 6,
    "ShadowBlur": 9,
    # Invisible edges for resizing beside the 1 px outline.
    "ResizeMargin": 4,
}

# The colour change of the buttons: the micro spring of the motion tokens
# (packages/distro-design/src/Motion.qml) and, at the Minimal animation
# level, the plain fade (Motion.fade, milliseconds).
MOTION = {
    "Response": 0.18,
    "Damping": 0.80,
    "Fade": 150,
}

# Colours as R,G,B[,A]. The frame keeps the colours of the Aurorae themes;
# the lit symbols are the semantic tokens of Tokens.qml (destructiveText,
# warning, success), checked by tests/decoration/check-dot-buttons.py.
THEMES = {
    "Dark": {
        "Header": "42,39,33,226", "HeaderInactive": "36,33,28,232",
        "Outline": "255,240,209,14", "OutlineInactive": "255,240,209,9",
        "Shadow": "0,0,0,150", "ShadowInactive": "0,0,0,90",
        "Text": "243,237,224", "TextInactive": "160,151,133",
        "Close": "#F0836A", "Minimize": "#EFBB4E", "Maximize": "#7CC48F",
    },
    "Light": {
        "Header": "240,234,222,226", "HeaderInactive": "245,241,232,232",
        "Outline": "56,43,20,34", "OutlineInactive": "56,43,20,22",
        "Shadow": "0,0,0,90", "ShadowInactive": "0,0,0,50",
        "Text": "38,35,28", "TextInactive": "112,104,86",
        "Close": "#B03A26", "Minimize": "#8F6212", "Maximize": "#2B7A4B",
    },
}


def metrics(scale):
    """(pitch, dot diameter) in device pixels at this scale."""
    if scale in DESIGNED:
        return DESIGNED[scale]
    pitch = max(3, int(3 * scale + 0.5))
    gap = max(1, round(pitch / 3))
    return pitch, pitch - gap


def span(scale):
    """Width and height of a symbol in device pixels."""
    pitch, dot = metrics(scale)
    return (GRID - 1) * pitch + dot


def dots(symbol, scale, shift=0.0):
    """The dots of a symbol at a scale as (x, y, diameter): the top left
    corner of each dot's square in device pixels."""
    pitch, dot = metrics(scale)
    return [(column * pitch + shift, row * pitch + shift, dot) for column, row in SYMBOLS[symbol]]


def number(value):
    return f"{value:g}"


def svg(symbol, scale, shift=0.0):
    size = span(scale)
    circles = []
    for x, y, diameter in dots(symbol, scale, shift):
        r = diameter / 2
        circles.append(f'<circle cx="{number(x + r)}" cy="{number(y + r)}" r="{number(r)}"/>')
    return (
        '<?xml version="1.0" encoding="UTF-8"?>\n'
        f'<svg xmlns="http://www.w3.org/2000/svg" width="{size}" height="{size}" viewBox="0 0 {size} {size}">\n'
        f'<g fill="#ffffff">\n' + "\n".join(circles) + "\n</g>\n</svg>\n")


def file_name(symbol, scale):
    return f"{symbol}@{scale:.2f}.svg"


def theme_conf():
    lines = ["# Generated by tools/dot-buttons.py.", "[Geometry]"]
    lines += [f"{key}={value}" for key, value in GEOMETRY.items()]
    lines.append("Scales=" + ",".join(f"{scale:.2f}" for scale in SCALES))
    lines += ["", "[Motion]"]
    lines += [f"{key}={value}" for key, value in MOTION.items()]
    for name, colours in THEMES.items():
        lines += ["", f"[{name}]"]
        lines += [f"{key}={value}" for key, value in colours.items()]
    return "\n".join(lines) + "\n"


def colour(text):
    """R,G,B[,A] or #RRGGBB as an RGBA tuple."""
    if text.startswith("#"):
        return tuple(int(text[i:i + 2], 16) for i in (1, 3, 5)) + (255,)
    values = [int(v) for v in text.split(",")]
    return tuple(values + [255] * (4 - len(values)))


def shadow(rgba):
    """The shadow around a window, in logical pixels, with the window's
    own shape left empty so the glass title bar shows only what is behind
    it. The picture is the nine-patch KWin stretches: corners of a large
    window's shadow around one middle pixel row and column, so the window
    is 2 radius + 1 pixels square at (ShadowSide, ShadowTop), and the
    decoration gives KWin that middle pixel as the inner shadow rectangle."""
    g = GEOMETRY
    side, top, bottom, radius = g["ShadowSide"], g["ShadowTop"], g["ShadowBottom"], g["Radius"]
    s = 4
    # Drawn around a window as large as the shadow is wide, so the blur
    # of one edge does not reach the other.
    big = 2 * radius + 2 * (side + top + bottom)
    width, height = 2 * side + big, top + big + bottom
    canvas = Image.new("RGBA", (width * s, height * s), (0, 0, 0, 0))
    window = (side * s, top * s, (side + big) * s - 1, (top + big) * s - 1)
    offset = g["ShadowOffset"] * s
    ImageDraw.Draw(canvas).rounded_rectangle(
        (window[0], window[1] + offset, window[2], window[3] + offset), radius=radius * s, fill=rgba)
    canvas = canvas.filter(ImageFilter.GaussianBlur(g["ShadowBlur"] * s))
    hole = Image.new("L", canvas.size, 255)
    ImageDraw.Draw(hole).rounded_rectangle(window, radius=radius * s, fill=0)
    alpha = Image.composite(canvas.getchannel("A"), Image.new("L", canvas.size, 0), hole)
    canvas.putalpha(alpha)
    canvas = canvas.resize((width, height), Image.LANCZOS)

    # Keep the corners and one middle row and column.
    left, right = side + radius, side + radius
    upper, lower = top + radius, bottom + radius
    middle_x, middle_y = width // 2, height // 2
    out = Image.new("RGBA", (left + 1 + right, upper + 1 + lower), (0, 0, 0, 0))
    columns = [(0, left, 0), (middle_x, middle_x + 1, left), (width - right, width, left + 1)]
    rows = [(0, upper, 0), (middle_y, middle_y + 1, upper), (height - lower, height, upper + 1)]
    for x0, x1, dx in columns:
        for y0, y1, dy in rows:
            out.paste(canvas.crop((x0, y0, x1, y1)), (dx, dy))
    return out


def main(argv):
    args = [a for a in argv[1:] if not a.startswith("--")]
    if len(args) != 1:
        sys.stderr.write(__doc__)
        return 2
    shift = 0.5 if "--misalign" in argv else 0.0
    output = Path(args[0])
    (output / "buttons").mkdir(parents=True, exist_ok=True)
    for symbol in SYMBOLS:
        for scale in SCALES:
            (output / "buttons" / file_name(symbol, scale)).write_text(svg(symbol, scale, shift), encoding="utf-8")
    (output / "theme.conf").write_text(theme_conf(), encoding="utf-8")
    for name, colours in THEMES.items():
        for state, key in (("active", "Shadow"), ("inactive", "ShadowInactive")):
            shadow(colour(colours[key])).save(output / f"shadow-{name.lower()}-{state}.png", optimize=True)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
