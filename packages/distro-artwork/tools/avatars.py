#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Draws the profile pictures of the account page: 24 original SVG images,
nature and abstract shapes in the system palette.

Usage: avatars.py OUTPUT_DIR

Each picture is a 512 x 512 square with a gradient ground and white or
tinted shapes that stay inside the central circle, so that a round crop
never cuts a shape. Everything is drawn here with plain paths and circles:
nothing is taken from another icon set, mascot or stock avatar. The files
are written as NN-name.svg; the package build exports each as a PNG.
"""
import math
import os
import sys

# The accents of the design tokens (Tokens.qml), each with a lighter and a
# darker end for the gradient ground.
GROUND = {
    "green": ("#46D3A2", "#1F7F60"),
    "blue": ("#58A6F0", "#1C5BA8"),
    "violet": ("#AE8DF0", "#5E3AA8"),
    "pink": ("#F083B0", "#B03A6C"),
    "red": ("#EE746F", "#A52E2A"),
    "orange": ("#F7A35E", "#B85A16"),
    "yellow": ("#EFCB6A", "#A87E12"),
    "gray": ("#B1B7BF", "#5F656D"),
    "night": ("#3A3A3E", "#1C1C1E"),
}
WHITE = "#FFFFFF"
INK = "#1C1C1E"


def svg(ground, body, title):
    top, bottom = GROUND[ground]
    return (
        '<svg xmlns="http://www.w3.org/2000/svg" width="512" height="512" viewBox="0 0 512 512">\n'
        f"<title>{title}</title>\n"
        '<defs><linearGradient id="g" x1="0" y1="0" x2="1" y2="1">'
        f'<stop offset="0" stop-color="{top}"/><stop offset="1" stop-color="{bottom}"/>'
        "</linearGradient></defs>\n"
        '<rect width="512" height="512" fill="url(#g)"/>\n'
        f"{body}\n</svg>\n"
    )


def circle(cx, cy, r, fill=WHITE, opacity=1.0):
    return f'<circle cx="{cx}" cy="{cy}" r="{r}" fill="{fill}" fill-opacity="{opacity}"/>'


def path(d, fill=WHITE, opacity=1.0, stroke=None, width=0, cap="round"):
    s = f' stroke="{stroke}" stroke-width="{width}" stroke-linecap="{cap}" stroke-linejoin="round"' if stroke else ""
    return f'<path d="{d}" fill="{fill if not stroke or fill != "none" else "none"}" fill-opacity="{opacity}"{s}/>'


def line_path(d, color=WHITE, width=22, opacity=1.0):
    return f'<path d="{d}" fill="none" stroke="{color}" stroke-opacity="{opacity}" stroke-width="{width}" stroke-linecap="round" stroke-linejoin="round"/>'


def polar(cx, cy, r, deg):
    a = math.radians(deg)
    return cx + r * math.cos(a), cy + r * math.sin(a)


def leaf():
    return "green", (
        path("M256 96 C372 140 400 280 256 416 C112 280 140 140 256 96 Z", WHITE, 0.95)
        + line_path("M256 150 L256 440", "#1F7F60", 14, 0.9)
        + line_path("M256 270 L320 220 M256 320 L196 270", "#1F7F60", 10, 0.7)
    )


def pine():
    return "green", (
        path("M256 84 L346 206 L296 206 L372 310 L300 310 L392 410 L120 410 L212 310 L140 310 L216 206 L166 206 Z", WHITE, 0.95)
        + f'<rect x="238" y="404" width="36" height="46" rx="8" fill="{WHITE}" fill-opacity="0.8"/>'
    )


def mountain():
    return "blue", (
        circle(352, 150, 38, "#FFE08A", 0.95)
        + path("M60 410 L216 170 L336 350 L392 270 L452 410 Z", WHITE, 0.55)
        + path("M110 410 L250 196 L390 410 Z", WHITE, 0.95)
        + path("M250 196 L288 256 L262 244 L250 266 L234 242 L212 254 Z", "#CFE6FB", 1)
    )


def wave():
    body = ""
    for i, (y, o) in enumerate([(196, 0.55), (256, 0.8), (316, 1.0)]):
        d = f"M80 {y} C140 {y-48} 196 {y-48} 256 {y} S372 {y+48} 432 {y}"
        body += line_path(d, WHITE, 26, o)
    return "blue", body


def sun():
    body = circle(256, 256, 84, "#FFF1C2", 1)
    for k in range(12):
        x1, y1 = polar(256, 256, 124, k * 30)
        x2, y2 = polar(256, 256, 170 if k % 2 == 0 else 150, k * 30)
        body += line_path(f"M{x1:.1f} {y1:.1f} L{x2:.1f} {y2:.1f}", "#FFF1C2", 20)
    return "orange", body


def moon():
    return "violet", (
        path("M300 96 C214 112 160 190 176 276 C192 362 270 420 356 404 C300 440 214 424 164 360 C112 292 128 188 196 134 C226 110 262 98 300 96 Z", "#F4EEFF", 1)
        + path("M330 160 L338 188 L366 196 L338 204 L330 232 L322 204 L294 196 L322 188 Z", WHITE, 0.95)
        + circle(398, 292, 12, WHITE, 0.9)
        + circle(354, 380, 8, WHITE, 0.7)
    )


def flower():
    body = ""
    for k in range(6):
        x, y = polar(256, 256, 78, k * 60 - 90)
        body += circle(f"{x:.1f}", f"{y:.1f}", 58, WHITE, 0.9)
    return "pink", body + circle(256, 256, 44, "#F7C948", 1)


def cloud():
    return "gray", (
        circle(206, 262, 62, WHITE, 1)
        + circle(284, 218, 78, WHITE, 1)
        + circle(350, 282, 56, WHITE, 1)
        + f'<rect x="150" y="262" width="256" height="76" rx="38" fill="{WHITE}"/>'
        + line_path("M196 392 L176 428 M262 392 L242 428 M328 392 L308 428", WHITE, 14, 0.7)
    )


def drop():
    return "blue", (
        path("M256 84 C332 188 388 252 388 322 C388 396 330 436 256 436 C182 436 124 396 124 322 C124 252 180 188 256 84 Z", WHITE, 0.95)
        + path("M196 330 C196 366 220 388 250 392", "none", 1, "#58A6F0", 16)
    )


def sprout():
    return "green", (
        line_path("M256 440 L256 250", WHITE, 22)
        + path("M256 270 C256 190 316 144 396 150 C400 232 346 282 256 270 Z", WHITE, 0.95)
        + path("M256 322 C256 262 206 232 140 238 C136 306 182 346 256 322 Z", WHITE, 0.75)
        + line_path("M170 440 L342 440", WHITE, 20, 0.8)
    )


def spiral():
    pts = []
    for i in range(0, 241):
        t = i / 240
        a = t * 4.6 * math.pi
        r = 12 + 150 * t
        x, y = 256 + r * math.cos(a), 256 + r * math.sin(a)
        pts.append(f"{x:.1f} {y:.1f}")
    return "yellow", line_path("M" + " L".join(pts), WHITE, 22)


def spark():
    return "yellow", (
        path("M256 78 C268 188 324 244 434 256 C324 268 268 324 256 434 C244 324 188 268 78 256 C188 244 244 188 256 78 Z", WHITE, 0.95)
        + path("M376 98 C379 124 392 137 418 140 C392 143 379 156 376 182 C373 156 360 143 334 140 C360 137 373 124 376 98 Z", WHITE, 0.8)
    )


def rings():
    return "night", (
        f'<circle cx="256" cy="256" r="164" fill="none" stroke="#2FAE85" stroke-width="22"/>'
        + f'<circle cx="256" cy="256" r="112" fill="none" stroke="#2FAE85" stroke-opacity="0.7" stroke-width="22"/>'
        + f'<circle cx="256" cy="256" r="60" fill="none" stroke="#2FAE85" stroke-opacity="0.45" stroke-width="22"/>'
        + circle(256, 256, 18, "#2FAE85", 1)
    )


def duo():
    return "violet", (
        circle(206, 256, 118, WHITE, 0.75) + circle(306, 256, 118, "#2777D1", 0.65)
    )


def arcs():
    body = ""
    for r, o in [(150, 0.5), (110, 0.7), (70, 0.95)]:
        body += line_path(f"M{256-r} 340 A{r} {r} 0 0 1 {256+r} 340", WHITE, 26, o)
    return "pink", body + circle(256, 340, 16, WHITE, 1)


def stripes():
    body = ""
    for k, o in enumerate([0.95, 0.7, 0.45, 0.25]):
        off = (k - 1.5) * 76
        body += line_path(f"M{150} {320+off} L{362} {160+off}", WHITE, 38, o)
    return "orange", body


def dots():
    body = ""
    for r in range(3):
        for c in range(3):
            body += circle(160 + c * 96, 160 + r * 96, 30, WHITE if (r + c) % 2 == 0 else "#2FAE85", 0.95)
    return "night", body


def triangles():
    return "red", (
        path("M256 100 L416 380 L96 380 Z", WHITE, 0.55)
        + path("M256 412 L96 132 L416 132 Z", WHITE, 0.55)
    )


def horizon():
    return "orange", (
        path("M116 300 A140 140 0 0 1 396 300 Z", "#FFE9B8", 1)
        + line_path("M96 340 L416 340", WHITE, 18, 0.95)
        + line_path("M140 384 L372 384", WHITE, 18, 0.65)
        + line_path("M190 428 L322 428", WHITE, 18, 0.4)
    )


def hills():
    return "green", (
        circle(356, 150, 44, "#FFF1C2", 0.95)
        + path("M40 380 C120 250 220 250 300 330 C340 370 400 300 472 270 L472 480 L40 480 Z", WHITE, 0.45)
        + path("M40 440 C140 330 240 340 320 390 C380 420 430 370 472 350 L472 480 L40 480 Z", WHITE, 0.9)
    )


def petals():
    body = ""
    for k in range(4):
        body += f'<ellipse cx="256" cy="168" rx="46" ry="92" fill="{WHITE}" fill-opacity="{0.95 if k % 2 == 0 else 0.6}" transform="rotate({k * 90} 256 256)"/>'
    return "violet", body + circle(256, 256, 26, "#F7C948", 1)


def pebbles():
    return "gray", (
        f'<ellipse cx="206" cy="330" rx="102" ry="68" fill="{WHITE}" fill-opacity="0.95"/>'
        + f'<ellipse cx="318" cy="268" rx="78" ry="54" fill="{WHITE}" fill-opacity="0.7"/>'
        + f'<ellipse cx="270" cy="186" rx="56" ry="40" fill="{WHITE}" fill-opacity="0.45"/>'
    )


def dunes():
    return "yellow", (
        circle(160, 160, 40, "#FFF1C2", 0.95)
        + path("M40 330 C140 250 230 290 300 340 C370 390 430 330 472 300 L472 480 L40 480 Z", WHITE, 0.5)
        + path("M40 410 C130 340 220 390 300 420 C370 446 430 410 472 390 L472 480 L40 480 Z", WHITE, 0.95)
    )


def aurora():
    return "night", (
        line_path("M70 300 C150 150 230 150 280 250 S390 330 442 190", "#2FAE85", 34, 0.9)
        + line_path("M70 364 C150 214 230 214 280 314 S390 394 442 254", "#8B5CD6", 34, 0.75)
        + line_path("M70 236 C150 86 230 86 280 186 S390 266 442 126", "#2777D1", 34, 0.55)
    )


AVATARS = [
    ("leaf", leaf, "A leaf"),
    ("pine", pine, "A pine tree"),
    ("mountain", mountain, "Mountains and a sun"),
    ("wave", wave, "Waves"),
    ("sun", sun, "A sun"),
    ("moon", moon, "A moon and stars"),
    ("flower", flower, "A flower"),
    ("cloud", cloud, "A rain cloud"),
    ("drop", drop, "A water drop"),
    ("sprout", sprout, "A sprout"),
    ("spiral", spiral, "A spiral"),
    ("spark", spark, "Sparkles"),
    ("rings", rings, "Concentric rings"),
    ("duo", duo, "Two overlapping circles"),
    ("arcs", arcs, "Nested arcs"),
    ("stripes", stripes, "Diagonal stripes"),
    ("dots", dots, "A grid of dots"),
    ("triangles", triangles, "Two triangles"),
    ("horizon", horizon, "A sunset over the horizon"),
    ("hills", hills, "Rolling hills"),
    ("petals", petals, "Four petals"),
    ("pebbles", pebbles, "Three pebbles"),
    ("dunes", dunes, "Sand dunes"),
    ("aurora", aurora, "Ribbons of light"),
]


def main():
    out = sys.argv[1]
    os.makedirs(out, exist_ok=True)
    for index, (name, draw, title) in enumerate(AVATARS, 1):
        ground, body = draw()
        with open(os.path.join(out, f"{index:02d}-{name}.svg"), "w", encoding="utf-8") as handle:
            handle.write(svg(ground, body, title))


if __name__ == "__main__":
    main()
