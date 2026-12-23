#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Checks that the dot-matrix window buttons sit on whole pixels.

Usage: check-dot-buttons.py --generator dot-buttons.py
                            [--render render-decoration --plugin PLUGIN --data DIR]
                            [--out DIR] [--tokens Tokens.qml --motion Motion.qml]
                            [--misalign]

1. Generates the symbols, and for every symbol and scale checks that each
   dot of the SVG is a circle inside a whole-pixel square, then draws the
   SVG with rsvg-convert (when installed) and checks that nothing is drawn
   outside the dots' squares.
2. With --render: draws the decoration plugin offscreen at 1.0, 1.25, 1.5
   and 2.0 (render-decoration), finds each symbol in the title bar and
   checks that it has exactly the size of its grid, that every drawn pixel
   lies in one of its dots' whole-pixel squares, and that the lit pictures
   have the buttons' colours.
3. With --tokens and --motion: checks that the colours and the spring of
   theme.conf are the design tokens.

Without --misalign both checks must pass; then the same checks run once
more on a grid moved by half a device pixel (dot-buttons.py --misalign),
and must fail, so a misaligned grid cannot go unnoticed. With --misalign
only the misaligned run is made, and the script reports its failures.
"""

import argparse
import importlib.util
import math
import os
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

from PIL import Image

DESIGN_SCALES = (1.00, 1.25, 1.50, 2.00)
TOLERANCE = 2  # channel difference that counts as drawn


def load_generator(path):
    spec = importlib.util.spec_from_file_location("dot_buttons", path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def generate(generator_path, target, misalign):
    command = [sys.executable, "-I", str(generator_path), str(target)]
    if misalign:
        command.append("--misalign")
    subprocess.run(command, check=True)


def squares(gen, symbol, scale):
    """The whole-pixel squares of a symbol's dots: (x0, y0, x1, y1)."""
    return [(int(x), int(y), int(x + d), int(y + d)) for x, y, d in gen.dots(symbol, scale)]


def inside(px, py, boxes):
    return any(x0 <= px < x1 and y0 <= py < y1 for x0, y0, x1, y1 in boxes)


def check_svgs(gen, data, failures):
    """Every circle of every SVG fills a whole-pixel square, and librsvg
    draws nothing outside the squares."""
    rsvg = shutil.which("rsvg-convert")
    checked = 0
    for symbol in gen.SYMBOLS:
        for scale in gen.SCALES:
            path = data / "buttons" / gen.file_name(symbol, scale)
            text = path.read_text(encoding="utf-8")
            boxes = []
            for cx, cy, r in re.findall(r'<circle cx="([\d.]+)" cy="([\d.]+)" r="([\d.]+)"/>', text):
                cx, cy, r = float(cx), float(cy), float(r)
                box = (cx - r, cy - r, cx + r, cy + r)
                if any(abs(v - round(v)) > 1e-9 for v in box):
                    failures.append(f"{path.name}: dot at {cx},{cy} is not on whole pixels: {box}")
                boxes.append(tuple(int(round(v)) for v in box))
            checked += 1
            if rsvg and scale in DESIGN_SCALES:
                png = data / (path.stem + ".png")
                subprocess.run([rsvg, "-o", str(png), str(path)], check=True)
                alpha = Image.open(png).getchannel("A")
                width, height = alpha.size
                stray = [(x, y) for y in range(height) for x in range(width)
                         if alpha.getpixel((x, y)) > TOLERANCE and not inside(x, y, boxes)]
                if stray:
                    failures.append(f"{path.name}: {len(stray)} pixels drawn outside the dots' squares, "
                                    f"first at {stray[0]}")
    return checked


def colour(text):
    text = text.strip()
    if text.startswith("#"):
        return tuple(int(text[i:i + 2], 16) for i in (1, 3, 5))
    return tuple(int(v) for v in text.split(",")[:3])


def distance(a, b):
    return sum((x - y) ** 2 for x, y in zip(a[:3], b[:3]))


def check_renders(gen, render, plugin, data, decoration, out, failures):
    """The symbols in the title bars render-decoration draws."""
    out.mkdir(parents=True, exist_ok=True)
    # The default window buttons are coloured circles (Nightly 4, item 28);
    # this test is about the dots, so its configuration asks for them.
    with tempfile.TemporaryDirectory() as config:
        rc = Path(config) / (os.environ.get("DISTRO_ID", "selvara") + "rc")
        rc.write_text("[Appearance]\nWindowButtonStyle=selvara\n", encoding="utf-8")
        environment = dict(os.environ, XDG_DATA_DIRS=str(data), XDG_CONFIG_HOME=config, QT_QPA_PLATFORM="offscreen")
        result = subprocess.run([str(render), str(plugin), str(out)], env=environment,
                                capture_output=True, text=True)
    if result.returncode != 0:
        failures.append(f"render-decoration failed: {result.stderr.strip()}")
        return 0
    themes = {}
    for line in (decoration / "theme.conf").read_text(encoding="utf-8").splitlines():
        match = re.match(r"^\[(\w+)\]$", line)
        if match:
            section = themes.setdefault(match.group(1), {})
        elif "=" in line and not line.startswith("#"):
            key, value = line.split("=", 1)
            section[key] = value

    checked = 0
    images = {}
    for line in (out / "cells.txt").read_text(encoding="utf-8").splitlines():
        name, symbol, x, y, w, h = line.split()
        variant, scale_text, _side, state = name.split("-")
        scale = float(scale_text)
        image = images.setdefault(name, Image.open(out / f"{name}.png").convert("RGB"))
        x0, y0 = int(round(float(x))), int(round(float(y)))
        x1, y1 = int(round(float(x) + float(w))), int(round(float(y) + float(h)))
        # Leave out the outline along the top of the title bar.
        margin = math.ceil(3 * scale)
        y0, y1 = y0 + margin, y1 - margin
        cell = image.crop((x0, y0, x1, y1))
        pixels = cell.load()
        counts = {}
        for py in range(cell.height):
            for px in range(cell.width):
                counts[pixels[px, py]] = counts.get(pixels[px, py], 0) + 1
        ground = max(counts, key=counts.get)
        drawn = [(px, py) for py in range(cell.height) for px in range(cell.width)
                 if max(abs(a - b) for a, b in zip(pixels[px, py], ground)) > TOLERANCE]
        label = f"{name} {symbol}"
        checked += 1
        if not drawn:
            failures.append(f"{label}: no symbol drawn")
            continue
        left = min(p[0] for p in drawn)
        top = min(p[1] for p in drawn)
        size_x = max(p[0] for p in drawn) - left + 1
        size_y = max(p[1] for p in drawn) - top + 1
        own = squares(gen, symbol, scale)
        first_x = min(b[0] for b in own)
        first_y = min(b[1] for b in own)
        expected_x = max(b[2] for b in own) - first_x
        expected_y = max(b[3] for b in own) - first_y
        if (size_x, size_y) != (expected_x, expected_y):
            failures.append(f"{label}: the symbol covers {size_x}x{size_y} pixels, its dots {expected_x}x{expected_y}")
        boxes = [(bx0 - first_x + left, by0 - first_y + top, bx1 - first_x + left, by1 - first_y + top)
                 for bx0, by0, bx1, by1 in own]
        stray = [p for p in drawn if not inside(p[0], p[1], boxes)]
        if stray:
            failures.append(f"{label}: {len(stray)} pixels outside the dots' squares, first at {stray[0]}")
        # The colour of the first dot: the title colour at rest, the
        # button's colour when lit.
        bx0, by0, bx1, by1 = boxes[0]
        strongest = max(((pixels[px, py], max(abs(a - b) for a, b in zip(pixels[px, py], ground)))
                         for py in range(by0, by1) for px in range(bx0, bx1)), key=lambda item: item[1])[0]
        section = themes["Dark" if variant == "dark" else "Light"]
        lit_colour = colour(section[{"close": "Close", "minimize": "Minimize", "maximize": "Maximize"}[symbol]])
        rest_colour = colour(section["Text"])
        # A small dot is laid over the title bar with soft edges, so its
        # colour lies on the way from the ground to the full colour: the way
        # is compared, not the distance, which favours the lighter one.
        def way(target):
            vector = [a - b for a, b in zip(target[:3], ground[:3])]
            length = sum(v * v for v in vector) ** 0.5 or 1
            return [v / length for v in vector]
        closer_to_lit = distance(way(strongest), way(lit_colour)) < distance(way(strongest), way(rest_colour))
        if state == "lit" and not closer_to_lit:
            failures.append(f"{label}: lit, but the dots are {strongest}, not the colour {lit_colour}")
        if state == "rest" and closer_to_lit:
            failures.append(f"{label}: at rest, but the dots are {strongest}, the lit colour")
    return checked


def check_tokens(gen, tokens_path, motion_path, failures):
    tokens = tokens_path.read_text(encoding="utf-8")

    def token(name, dark):
        match = re.search(rf"readonly property color {name}:\s*(.+)$", tokens, re.MULTILINE)
        value = match.group(1).strip()
        ternary = re.fullmatch(r'tokens\.dark \? "(#\w+)" : "(#\w+)"', value)
        if ternary:
            return ternary.group(1 if dark else 2).upper()
        return value.strip('"').upper()

    for variant, dark in (("Dark", True), ("Light", False)):
        for key, name in (("Close", "destructiveText"), ("Minimize", "warning"), ("Maximize", "success")):
            ours = gen.THEMES[variant][key].upper()
            theirs = token(name, dark)
            if ours != theirs:
                failures.append(f"theme.conf {variant} {key} is {ours}, the token {name} is {theirs}")
    motion = motion_path.read_text(encoding="utf-8")
    micro = re.search(r"micro: SpringPreset \{ response: ([\d.]+); damping: ([\d.]+) \}", motion)
    fade = re.search(r"readonly property int fade: (\d+)", motion)
    if (float(micro.group(1)), float(micro.group(2))) != (gen.MOTION["Response"], gen.MOTION["Damping"]):
        failures.append(f"theme.conf spring {gen.MOTION} is not Motion.micro {micro.groups()}")
    if int(fade.group(1)) != gen.MOTION["Fade"]:
        failures.append(f"theme.conf fade {gen.MOTION['Fade']} is not Motion.fade {fade.group(1)}")


def run(args, gen, misalign, work):
    failures = []
    render_failures = []
    data = work / ("misaligned" if misalign else "aligned") / "data"
    decoration = data / "@DISTRO_ID@" / "decoration"
    if "@" in str(decoration):
        # Run from the repository: the package's data directory name.
        decoration = data / os.environ.get("DISTRO_ID", "selvara") / "decoration"
    generate(args.generator, decoration, misalign)
    svgs = check_svgs(gen, decoration, failures)
    renders = 0
    if args.render:
        renders = check_renders(gen, args.render, args.plugin, data, decoration, (args.out or work) / ("misaligned" if misalign else "aligned"),
                                render_failures)
    return failures + render_failures, svgs, renders, render_failures


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--generator", type=Path, required=True)
    parser.add_argument("--render", type=Path)
    parser.add_argument("--plugin", type=Path)
    parser.add_argument("--out", type=Path)
    parser.add_argument("--tokens", type=Path)
    parser.add_argument("--motion", type=Path)
    parser.add_argument("--misalign", action="store_true")
    args = parser.parse_args()
    gen = load_generator(args.generator)

    with tempfile.TemporaryDirectory() as temporary:
        work = Path(temporary)
        if args.misalign:
            failures, svgs, renders, _ = run(args, gen, True, work)
            for failure in failures:
                print("FAIL", failure)
            print(f"misaligned grid: {svgs} symbols, {renders} rendered buttons, {len(failures)} failures")
            return 1 if failures else 0

        failures, svgs, renders, _ = run(args, gen, False, work)
        if args.tokens and args.motion:
            check_tokens(gen, args.tokens, args.motion, failures)
        for failure in failures:
            print("FAIL", failure)
        print(f"aligned grid: {svgs} symbols, {renders} rendered buttons, {len(failures)} failures")

        broken, _, _, broken_renders = run(args, gen, True, work)
        print(f"misaligned grid (must fail): {len(broken)} failures, {len(broken_renders)} of them in the "
              f"rendered decoration, for example:")
        for failure in broken[:2] + broken_renders[:2]:
            print("  ", failure)
        if not broken or (args.render and not broken_renders):
            failures.append("the check did not catch a grid moved by half a pixel")
            print("FAIL the check did not catch a grid moved by half a pixel")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
