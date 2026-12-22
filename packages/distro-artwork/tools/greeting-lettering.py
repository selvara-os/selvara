#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Draw the greetings of the @DISTRO_NAME@ Welcome app (ADR-0165).

Usage: greeting-lettering.py FONT OUTPUT_DIR

The letter shapes come from an open-licensed connected script font
(Dancing Script, SIL Open Font License 1.1, Debian fonts-dancingscript):
each word is one joined shape with the font's thin upstrokes, thick
downstrokes and tapered ends, slanted to about 12 degrees. The pen path
that writes it is found from the shape itself: the word is rasterised,
thinned to a one-pixel skeleton, and the skeleton is walked from left to
right, so a mask can follow the pen letter by letter. The page shows each
word written in turn: slower on curves, faster on straight parts, easing
at the end.

Writes one SVG per greeting (the shape, its pen path and the timing of
each point along the path) and preview.html. Pending Davide's approval.
"""

import json
import math
import subprocess
import sys
import tempfile
from pathlib import Path

import numpy as np
from fontTools.pens.svgPathPen import SVGPathPen
from fontTools.pens.transformPen import TransformPen
from fontTools.ttLib import TTFont

GREETINGS = ("hello", "ciao", "bonjour", "hallo", "hola")
SIZE = 160                 # font size in output units
TARGET_SLANT = 12.0        # degrees from the vertical
# Dancing Script's stems lean about 19 degrees: measured against 12-degree
# guide lines drawn over "hill" (a fitted line is thrown off by the loops).
DESIGN_SLANT = 19.0
MARGIN = 40
RASTER = 2                 # raster pixels per output unit, for the skeleton


def word_path(font, word, extra_slant):
    """The word as one SVG path, in output units, y down, with its width
    and height."""
    glyph_set = font.getGlyphSet()
    cmap = font.getBestCmap()
    hmtx = font["hmtx"]
    scale = SIZE / font["head"].unitsPerEm
    ascent = font["hhea"].ascent * scale
    descent = -font["hhea"].descent * scale
    skew = math.tan(math.radians(extra_slant))
    pen = SVGPathPen(glyph_set)
    x = 0.0
    for char in word:
        name = cmap[ord(char)]
        # x' = x + skew * y, then flip y and move below the margin.
        transform = (scale, 0, skew * scale, -scale, MARGIN + x + skew * descent, MARGIN + ascent)
        glyph_set[name].draw(TransformPen(pen, transform))
        x += hmtx[name][0] * scale
    width = MARGIN * 2 + x + skew * (ascent + descent)
    height = MARGIN * 2 + ascent + descent
    return pen.getCommands(), math.ceil(width), math.ceil(height)


def rasterise(path, width, height):
    svg = (f'<svg xmlns="http://www.w3.org/2000/svg" width="{width * RASTER}" height="{height * RASTER}" '
           f'viewBox="0 0 {width} {height}"><rect width="100%" height="100%" fill="black"/>'
           f'<path d="{path}" fill="white"/></svg>')
    with tempfile.TemporaryDirectory() as tmp:
        src, png = Path(tmp) / "w.svg", Path(tmp) / "w.png"
        src.write_text(svg)
        subprocess.run(["rsvg-convert", str(src), "-o", str(png)], check=True)
        from PIL import Image
        image = np.asarray(Image.open(png).convert("L"))
    return image > 127


def thin(mask):
    """Zhang-Suen thinning to a one-pixel skeleton."""
    image = np.pad(mask.astype(np.uint8), 1)
    changed = True
    while changed:
        changed = False
        for step in (0, 1):
            p = image
            n = [np.roll(np.roll(p, dy, 0), dx, 1) for dy, dx in
                 ((1, 0), (1, -1), (0, -1), (-1, -1), (-1, 0), (-1, 1), (0, 1), (1, 1))]
            # Neighbours P2..P9 clockwise from north: roll by +1 brings the
            # pixel above into place.
            p2, p3, p4, p5, p6, p7, p8, p9 = n
            b = sum(n)
            seq = [p2, p3, p4, p5, p6, p7, p8, p9, p2]
            a = sum(((seq[i] == 0) & (seq[i + 1] == 1)).astype(np.uint8) for i in range(8))
            if step == 0:
                c = (p2 * p4 * p6 == 0) & (p4 * p6 * p8 == 0)
            else:
                c = (p2 * p4 * p8 == 0) & (p2 * p6 * p8 == 0)
            remove = (p == 1) & (b >= 2) & (b <= 6) & (a == 1) & c
            if remove.any():
                image = image & ~remove
                image = image.astype(np.uint8)
                changed = True
    return image[1:-1, 1:-1].astype(bool)


NEIGHBOURS = [(-1, -1), (-1, 0), (-1, 1), (0, -1), (0, 1), (1, -1), (1, 0), (1, 1)]


def graph(skeleton):
    pixels = set(zip(*np.nonzero(skeleton)))
    adjacency = {p: [(p[0] + dy, p[1] + dx) for dy, dx in NEIGHBOURS if (p[0] + dy, p[1] + dx) in pixels]
                 for p in pixels}
    return adjacency


def prune(adjacency, shortest):
    """Removes short spurs: branches from an end point to a junction
    shorter than shortest pixels."""
    for _ in range(3):
        ends = [p for p, n in adjacency.items() if len(n) == 1]
        for end in ends:
            branch = [end]
            previous, current = None, end
            while True:
                nexts = [q for q in adjacency.get(current, []) if q != previous]
                if len(nexts) != 1 or len(adjacency.get(nexts[0], [])) > 2:
                    junction = len(nexts) == 1
                    break
                previous, current = current, nexts[0]
                branch.append(current)
                if len(branch) > shortest:
                    break
            if len(branch) <= shortest and junction:
                for p in branch:
                    for q in adjacency.pop(p, []):
                        if q in adjacency:
                            adjacency[q] = [r for r in adjacency[q] if r != p]
    return adjacency


def pen_order(adjacency):
    """Walks the skeleton like a pen: from the leftmost end, always on to
    the unvisited neighbour that keeps the direction best; when a branch
    ends, the pen runs back to the last fork (fast) and goes on; a new
    stroke (the dot of an i) starts at the leftmost unvisited pixel."""
    visited = set()
    strokes = []
    while len(visited) < len(adjacency):
        rest = [p for p in adjacency if p not in visited]
        ends = [p for p in rest if len(adjacency[p]) <= 1]
        start = min(ends or rest, key=lambda p: (p[1], p[0]))
        stroke = [(start, False)]
        visited.add(start)
        stack = [start]
        direction = (0, 1)
        while stack:
            current = stack[-1]
            options = [q for q in adjacency[current] if q not in visited]
            if not options:
                stack.pop()
                if stack:
                    stroke.append((stack[-1], True))
                continue
            nxt = max(options, key=lambda q: (q[0] - current[0]) * direction[0] + (q[1] - current[1]) * direction[1])
            direction = (nxt[0] - current[0], nxt[1] - current[1])
            visited.add(nxt)
            stack.append(nxt)
            stroke.append((nxt, False))
        strokes.append(stroke)
    # Writing order: the main strokes by where they start, then the short
    # ones (the dots of i and j), as a hand dots them after the word.
    longest = max(len(s) for s in strokes)
    strokes.sort(key=lambda s: (len(s) < 0.15 * longest, s[0][0][1]))
    return strokes


def to_path_and_timing(strokes):
    """Simplifies each stroke, and gives every point the time the pen
    reaches it: forward drawing slows on curves, running back is quick,
    and the last part eases out."""
    points = []      # (x, y, new_stroke, back)
    for stroke in strokes:
        # Smooth the pixel steps with a short moving average.
        ys = np.array([p[0][0] for p in stroke], dtype=float)
        xs = np.array([p[0][1] for p in stroke], dtype=float)
        if len(stroke) > 5:
            kernel = np.ones(5) / 5
            ys[2:-2] = np.convolve(ys, kernel, mode="valid")
            xs[2:-2] = np.convolve(xs, kernel, mode="valid")
        stroke = [((y, x), back) for y, x, (_, back) in zip(ys, xs, stroke)]
        thinned = stroke[::3] + [stroke[-1]]
        for i, ((y, x), back) in enumerate(thinned):
            points.append((x / RASTER, y / RASTER, i == 0, back))
    path = []
    weights = [0.0]
    lengths = [0.0]
    for i, (x, y, new, back) in enumerate(points):
        path.append(f"{'M' if new else 'L'}{x:.1f},{y:.1f}")
        if i == 0:
            continue
        px, py = points[i - 1][0], points[i - 1][1]
        length = 0.0 if new else math.hypot(x - px, y - py)
        turn = 0.0
        if i >= 2 and not new and not points[i - 1][2]:
            ax, ay = px - points[i - 2][0], py - points[i - 2][1]
            bx, by = x - px, y - py
            if math.hypot(ax, ay) > 0 and math.hypot(bx, by) > 0:
                turn = abs(math.atan2(ax * by - ay * bx, ax * bx + ay * by))
        speed = 0.25 if back else 1.0 / (1.0 + 2.5 * turn)
        # A pen lift between strokes takes a moment too.
        weights.append(weights[-1] + (12.0 if new else length / speed))
        lengths.append(lengths[-1] + length)
    total = weights[-1] or 1.0
    full = lengths[-1] or 1.0
    # Pairs of (share of time, share of path length). The time is eased
    # out over the last fifth, so the pen slows as it finishes.
    timing = []
    for w, l in zip(weights, lengths):
        t = w / total
        eased = t if t < 0.8 else 0.8 + 0.2 * math.sin((t - 0.8) / 0.2 * math.pi / 2)
        timing.append([round(eased, 4), round(l / full, 4)])
    return " ".join(path), timing


def thickness(mask):
    """Twice the largest distance from the shape's inside to its edge,
    in output units: the width of the revealing pen."""
    inside = mask.copy()
    depth = 0
    while inside.any():
        depth += 1
        inside = inside & np.roll(inside, 1, 0) & np.roll(inside, -1, 0) & np.roll(inside, 1, 1) & np.roll(inside, -1, 1)
    return 2 * depth / RASTER


def greeting(font, word, extra_slant):
    shape, width, height = word_path(font, word, extra_slant)
    mask = rasterise(shape, width, height)
    adjacency = prune(graph(thin(mask)), shortest=6 * RASTER)
    path, timing = to_path_and_timing(pen_order(adjacency))
    pen_width = round(thickness(mask) + 6, 1)
    svg = (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {width} {height}" width="{width}" height="{height}">\n'
           f'  <!-- "{word}": letter shapes from Dancing Script (SIL OFL 1.1), slanted; pen path traced from them. -->\n'
           f'  <defs><mask id="pen-{word}" maskUnits="userSpaceOnUse"><path class="pen" d="{path}" fill="none" '
           f'stroke="white" stroke-width="{pen_width}" stroke-linecap="round" stroke-linejoin="round"/></mask></defs>\n'
           f'  <path class="ink" d="{shape}" fill="#FFFFFF" mask="url(#pen-{word})"/>\n'
           f'</svg>\n')
    return svg, timing


PREVIEW = """<!doctype html>
<html lang="en"><head><meta charset="utf-8"><title>Greeting lettering</title>
<style>
body{margin:0;background:#0A0F0D;color:#E8EEEC;font-family:Inter,sans-serif;display:grid;place-items:center;min-height:100vh}
.stage{width:min(92vw,960px);aspect-ratio:3/1;display:grid;place-items:center}
.stage svg{max-width:100%;max-height:100%}
p{color:#6F7A76;font-size:13px;text-align:center}
</style></head><body>
<div><div class="stage" id="stage"></div>
<p>Pending Davide's approval: the greetings of the Welcome app, written by a pen that follows each letter.</p></div>
<script>
const words = WORDS;
const timings = TIMINGS;
const duration = 2600;
let index = 0;
function write() {
  const stage = document.getElementById('stage');
  stage.innerHTML = words[index];
  const pen = stage.querySelector('.pen');
  const timing = timings[index];
  // Lengths along the pen path at each point.
  const length = pen.getTotalLength();
  pen.style.strokeDasharray = length;
  pen.style.strokeDashoffset = length;
  const start = performance.now();
  function frame(now) {
    const t = Math.min(1, (now - start) / duration);
    // timing holds [share of time, share of length] for every point.
    let i = 1;
    while (i < timing.length - 1 && timing[i][0] < t) i++;
    const [t0, l0] = timing[i - 1], [t1, l1] = timing[i];
    const f = t1 > t0 ? l0 + (l1 - l0) * (t - t0) / (t1 - t0) : l1;
    pen.style.strokeDashoffset = length * (1 - Math.min(1, f));
    if (t < 1) requestAnimationFrame(frame);
  }
  requestAnimationFrame(frame);
  index = (index + 1) % words.length;
}
write();
setInterval(write, 4200);
</script></body></html>
"""


def main(argv):
    if len(argv) != 3:
        sys.stderr.write(__doc__)
        return 2
    font = TTFont(argv[1])
    output = Path(argv[2])
    output.mkdir(parents=True, exist_ok=True)
    extra = TARGET_SLANT - DESIGN_SLANT
    svgs, timings = [], []
    for word in GREETINGS:
        svg, timing = greeting(font, word, extra)
        (output / f"{word}.svg").write_text(svg, encoding="utf-8")
        svgs.append(svg)
        timings.append(timing)
    (output / "preview.html").write_text(
        PREVIEW.replace("WORDS", json.dumps(svgs)).replace("TIMINGS", json.dumps(timings)), encoding="utf-8")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
