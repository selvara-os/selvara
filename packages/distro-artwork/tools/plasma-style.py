#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Generate the @DISTRO_NAME@ Plasma style (a KSvg "desktoptheme").

Usage: plasma-style.py ID NAME OUTPUT_DIR

Writes OUTPUT_DIR/ID/ with metadata.json, plasmarc and every SVG file and
element that KWin, the Plasma libraries and Plasma's QML components can ask
of a Plasma style (ADR-0360): the Alt+Tab switcher, the overview and its
search field, the snap outline, on-screen messages, the screen edge glow,
the tiles editor, KDE's settings pages and, for completeness, the parts
only Plasma's own panel uses. With every file present, KSvg never falls
back to Plasma's "default" style, which is left out of the image.

One style serves the light and the dark appearance: shapes are drawn with
KSvg's stylesheet classes (ColorScheme-Text, -Background, -Highlight and
the others), whose colours KSvg fills in from the current colour scheme.
The values come from the design tokens (packages/distro-design/src/
Tokens.qml): radius 12 for panels and dialogs, 10 for menus and tooltips,
6 for rows, hairline borders at 10% of the text colour, the accent only
for selection, focus and progress, symbols drawn with a 1.5 px stroke.

QtSvg, which KSvg uses, renders only the element asked for and has no
clipping, so every piece of a nine-piece frame is drawn on its own:
corners as arcs, edges as strips, the centre as a rectangle, each inside
an invisible square that fixes its size. Shadows are gradients, never
bitmaps.
"""

import gzip
import json
import math
import sys
from pathlib import Path

# The colours KSvg substitutes at load time; these defaults (the dark
# scheme) only matter to programs that render the files without KSvg.
STYLESHEET_DEFAULTS = {
    "Text": "#F2F2F2", "Background": "#1C1C1E", "Highlight": "@DISTRO_COLOR_ACCENT@", "HighlightedText": "#0B1F18",
    "PositiveText": "#30D158", "NeutralText": "#FFD60A", "NegativeText": "#F26D72",
    "ButtonText": "#F2F2F2", "ButtonBackground": "#2C2C2E", "ButtonFocus": "@DISTRO_COLOR_ACCENT@", "ButtonHover": "@DISTRO_COLOR_ACCENT@",
    "ViewText": "#F2F2F2", "ViewBackground": "#1C1C1E", "ViewFocus": "@DISTRO_COLOR_ACCENT@", "ViewHover": "@DISTRO_COLOR_ACCENT@",
    "TooltipText": "#F2F2F2", "TooltipBackground": "#2C2C2E",
    "ComplementaryText": "#F5F5F7", "ComplementaryBackground": "#141416",
    "HeaderText": "#F2F2F2", "HeaderBackground": "#242426",
}

# Paints: a stylesheet class (or a fixed colour) and an opacity.
TEXT = "Text"
SURFACE = "TooltipBackground"   # the glass surface: #2C2C2E dark, #FFFFFF light
GROUND = "Background"           # the window ground
BUTTON = "ButtonBackground"
VIEW = "ViewBackground"
ACCENT = "Highlight"
ON_ACCENT = "HighlightedText"
FOCUS = "ButtonFocus"
NEGATIVE = "NegativeText"
NEUTRAL = "NeutralText"

# Opacities from the tokens.
HAIRLINE = 0.10       # border
SEPARATOR = 0.08
HOVER = 0.08          # controlHover over the ground
PRESSED = 0.14        # controlPressed
TINT = 0.22           # selectionTint
HIGHLIGHT_EDGE = 0.10 # the glass top highlight, white
SYMBOL = 1.5          # stroke of line symbols

# Shadows of panels, menus and popovers (section 6.5: a contact shadow and
# a short soft one), as opacity of black by distance from the edge.
PANEL_SHADOW = ((0, 0.26), (1, 0.19), (2, 0.13), (4, 0.075), (7, 0.035), (10, 0.012), (12, 0.0))
SMALL_SHADOW = ((0, 0.10), (1, 0.05), (2, 0.0))


def fmt(v):
    return f"{v:.4f}".rstrip("0").rstrip(".") if isinstance(v, float) else str(v)


def paint_attr(paint, kind="fill", width=None):
    """SVG attributes drawing with a stylesheet class or a fixed colour."""
    colour, opacity = paint
    if colour.startswith("#"):
        style = f"{kind}:{colour};{kind}-opacity:{fmt(opacity)}"
        cls = ""
    else:
        style = f"{kind}:currentColor;{kind}-opacity:{fmt(opacity)}"
        cls = f' class="ColorScheme-{colour}"'
    if kind == "stroke":
        style = "fill:none;" + style + f";stroke-width:{fmt(width)}"
    return f'{cls} style="{style}"'


def TRANSFORMS(s):
    """How the top-left corner and the top edge, drawn in a square of side
    s, become the other corners and edges."""
    return {
        "topleft": "", "topright": f"translate({s},0) scale(-1,1)",
        "bottomleft": f"translate(0,{s}) scale(1,-1)", "bottomright": f"translate({s},{s}) scale(-1,-1)",
        "top": "", "bottom": f"translate(0,{s}) scale(1,-1)",
        "left": f"translate(0,{s}) rotate(-90)", "right": f"translate({s},0) rotate(90)",
    }


class Doc:
    """One SVG file: named elements laid out side by side."""

    def __init__(self):
        self.parts = []
        self.defs = []
        self.ids = set()
        self.x = 0
        self.height = 0
        self.gradients = 0

    def _place(self, width, height):
        x = self.x
        self.x += math.ceil(width) + 4
        self.height = max(self.height, math.ceil(height))
        return x

    def element(self, name, width, height, body=""):
        """An element whose bounds are width x height, drawn by body in
        local coordinates."""
        assert name not in self.ids, name
        self.ids.add(name)
        x = self._place(width, height)
        bounds = f'<rect width="{fmt(width)}" height="{fmt(height)}" fill="#000000" fill-opacity="0"/>'
        self.parts.append(f'<g id="{name}" transform="translate({x},0)">{bounds}{body}</g>')

    def hint(self, name, width, height):
        """A hint: KSvg reads only its size (margins, insets, sizes) or its
        presence (tiling, stretching)."""
        self.element(name, width, height)

    def margins(self, prefix, top, right=None, bottom=None, left=None, kind="margin"):
        right = top if right is None else right
        bottom = top if bottom is None else bottom
        left = right if left is None else left
        p = f"{prefix}-" if prefix else ""
        tiny = 0.0001
        self.hint(f"{p}hint-top-{kind}", 2, top or tiny)
        self.hint(f"{p}hint-bottom-{kind}", 2, bottom or tiny)
        self.hint(f"{p}hint-left-{kind}", left or tiny, 2)
        self.hint(f"{p}hint-right-{kind}", right or tiny, 2)

    def gradient(self, kind, attrs, stops, colour=None):
        """A gradient of black, or of a stylesheet class, by opacity."""
        self.gradients += 1
        gid = f"g{self.gradients}"
        if colour:
            body = "".join(f'<stop offset="{fmt(o)}" class="ColorScheme-{colour}" '
                           f'style="stop-color:currentColor;stop-opacity:{fmt(a)}"/>' for o, a in stops)
        else:
            body = "".join(f'<stop offset="{fmt(o)}" stop-color="#000000" stop-opacity="{fmt(a)}"/>' for o, a in stops)
        self.defs.append(f'<{kind}Gradient id="{gid}" gradientUnits="userSpaceOnUse" {attrs}>{body}</{kind}Gradient>')
        return gid

    # Nine-piece frames.

    def frame(self, prefix, layers, side, pieces=None):
        """A rounded frame cut into nine pieces of side x side. layers are
        drawn in order; each is one of
          ("fill", paint, inset, radius)
          ("stroke", paint, width, inset, radius)
          ("highlight", paint, inset, radius)  a 1 px line along the top only
        where inset is the distance of the shape from the frame's edge."""
        for layer in layers:
            inset, radius = layer[-2], layer[-1]
            assert inset + radius <= side + 1e-6, (prefix, layer, side)
        s = side
        transforms = dict(TRANSFORMS(s), center="")
        for piece in pieces or transforms:
            top_side = piece in ("topleft", "topright", "top")
            if piece == "center":
                body = self._center(layers, s)
            elif piece in ("top", "bottom", "left", "right"):
                body = self._edge(layers, s, top_side)
            else:
                body = self._corner(layers, s, top_side)
            t = transforms[piece]
            if t:
                body = f'<g transform="{t}">{body}</g>'
            self.element(f"{prefix}-{piece}" if prefix else piece, s, s, body)

    @staticmethod
    def _corner(layers, s, top_side):
        out = []
        for layer in layers:
            kind = layer[0]
            if kind == "fill":
                _, paint, o, r = layer
                if r <= 0:
                    out.append(f'<rect x="{fmt(o)}" y="{fmt(o)}" width="{fmt(s - o)}" height="{fmt(s - o)}"{paint_attr(paint)}/>')
                else:
                    out.append(f'<path d="M{fmt(o)},{s} V{fmt(o + r)} A{fmt(r)},{fmt(r)} 0 0 1 {fmt(o + r)},{fmt(o)} '
                               f'H{s} V{s} Z"{paint_attr(paint)}/>')
            elif kind == "stroke":
                # A ring between two arcs, filled rather than stroked: QtSvg
                # counts half the stroke width outside a stroked path in
                # the bounds, which would change the size of the piece.
                _, paint, w, o, r = layer
                ri = max(r - w, 0)
                out.append(f'<path d="M{fmt(o)},{s} V{fmt(o + r)} A{fmt(r)},{fmt(r)} 0 0 1 {fmt(o + r)},{fmt(o)} H{s} '
                           f'V{fmt(o + w)} H{fmt(o + w + ri)} A{fmt(ri)},{fmt(ri)} 0 0 0 {fmt(o + w)},{fmt(o + w + ri)} '
                           f'V{s} Z"{paint_attr(paint)}/>')
            elif kind == "highlight" and top_side:
                # A 1 px band along the top, rising from halfway round the
                # corner, so the light fades in along the curve.
                _, paint, o, r = layer
                r0, r1 = r, max(r - 1, 0)
                cx = cy = o + r
                a = math.radians(45)
                out.append(f'<path d="M{fmt(cx - r0 * math.cos(a))},{fmt(cy - r0 * math.sin(a))} '
                           f'A{fmt(r0)},{fmt(r0)} 0 0 1 {fmt(cx)},{fmt(o)} H{s} V{fmt(o + 1)} H{fmt(cx)} '
                           f'A{fmt(r1)},{fmt(r1)} 0 0 0 {fmt(cx - r1 * math.cos(a))},{fmt(cy - r1 * math.sin(a))} Z"'
                           f'{paint_attr(paint)}/>')
        return "".join(out)

    @staticmethod
    def _edge(layers, s, top_side):
        out = []
        for layer in layers:
            kind = layer[0]
            if kind == "fill":
                _, paint, o, _r = layer
                out.append(f'<rect y="{fmt(o)}" width="{s}" height="{fmt(s - o)}"{paint_attr(paint)}/>')
            elif kind == "stroke":
                _, paint, w, o, _r = layer
                out.append(f'<rect y="{fmt(o)}" width="{s}" height="{fmt(w)}"{paint_attr(paint)}/>')
            elif kind == "highlight" and top_side:
                _, paint, o, _r = layer
                out.append(f'<rect y="{fmt(o)}" width="{s}" height="1"{paint_attr(paint)}/>')
        return "".join(out)

    @staticmethod
    def _center(layers, s):
        return "".join(f'<rect width="{s}" height="{s}"{paint_attr(layer[1])}/>' for layer in layers if layer[0] == "fill")

    def shadow(self, prefix, padding, radius, profile=PANEL_SHADOW):
        """A shadow around a rounded rectangle of the given corner radius,
        reaching padding pixels out. Pieces are (padding + radius) square:
        the outer part holds the shadow, the part under the surface is
        empty, so a translucent surface never shows its own shadow."""
        s = padding + radius
        stops = [(0, 0)]
        if radius > 0:
            stops.append((max(radius - 0.01, 0) / s, 0))
        stops += [((radius + min(d, padding)) / s, a) for d, a in profile if d <= padding]
        corner = self.gradient("radial", f'cx="{s}" cy="{s}" r="{s}" fx="{s}" fy="{s}"', stops)
        edge_stops = [(min(d, padding) / padding, a) for d, a in profile if d <= padding]
        edge = self.gradient("linear", f'x1="0" y1="{padding}" x2="0" y2="0"', edge_stops)
        for piece, t in TRANSFORMS(s).items():
            if piece in ("top", "bottom", "left", "right"):
                body = f'<rect width="{s}" height="{padding}" fill="url(#{edge})"/>'
            else:
                body = f'<rect width="{s}" height="{s}" fill="url(#{corner})"/>'
            if t:
                body = f'<g transform="{t}">{body}</g>'
            self.element(f"{prefix}-{piece}", s, s, body)
        self.element(f"{prefix}-center", s, s)
        self.margins(prefix, padding)

    def write(self, path):
        style = "".join(f".ColorScheme-{k}{{color:{v};}}" for k, v in STYLESHEET_DEFAULTS.items())
        svg = (f'<svg xmlns="http://www.w3.org/2000/svg" width="{self.x}" height="{self.height}" '
               f'viewBox="0 0 {self.x} {self.height}">\n'
               f'<style id="current-color-scheme" type="text/css">{style}</style>\n'
               f'<defs>{"".join(self.defs)}</defs>\n' + "\n".join(self.parts) + "\n</svg>\n")
        path.parent.mkdir(parents=True, exist_ok=True)
        # mtime 0: the same input gives the same bytes (reproducible builds).
        with open(path, "wb") as raw, gzip.GzipFile(fileobj=raw, mode="wb", mtime=0, filename="") as out:
            out.write(svg.encode("utf-8"))


# Looks shared by several files.

def glass(opacity, radius, border=True, highlight=True):
    """A glass surface: the surface colour at opacity, a hairline, the
    light top edge."""
    layers = [("fill", (SURFACE, opacity), 0, radius)]
    if border:
        layers.append(("stroke", (TEXT, HAIRLINE), 1, 0, radius))
    if highlight:
        layers.append(("highlight", ("#FFFFFF", HIGHLIGHT_EDGE), 1, radius - 1))
    return layers


def plain(paint, radius, stroke=None):
    layers = [("fill", paint, 0, radius)] if paint else [("fill", (TEXT, 0), 0, radius)]
    if stroke:
        layers.append(("stroke", stroke, 1, 0, radius))
    return layers


def ring(paint, width, radius):
    """A ring of the given width at the outer edge, nothing inside (the
    centre still exists, transparent, so KSvg sees the prefix)."""
    return [("fill", (TEXT, 0), 0, radius), ("stroke", paint, width, 0, radius)]


def mask(doc, prefix, radius, side):
    doc.frame(prefix, [("fill", ("#000000", 1), 0, radius)], side)


def surface_file(radius, opacity, margin, shadow=True, extra=None, insets=True):
    """dialogs/background, widgets/tooltip, widgets/panel-background and
    their opaque, solid and translucent variants."""
    doc = Doc()
    doc.frame("", glass(opacity, radius), radius)
    mask(doc, "mask", radius, radius)
    doc.hint("hint-tile-center", 4, 4)
    doc.margins("", margin)
    if insets:
        doc.margins("", 0, kind="inset")
    if shadow:
        doc.shadow("shadow", radius, radius)
        doc.margins("shadow", 0, kind="inset")
    if extra:
        extra(doc)
    return doc


def thick(margin):
    def add(doc):
        doc.element("thick-center", 4, 4, f'<rect width="4" height="4"{paint_attr((SURFACE, 0))}/>')
        doc.margins("thick", margin)
    return add


# Symbols, 16 px on a 16 px grid, monochrome, 1.5 px stroke.

def stroke_path(d, paint=(TEXT, 1), width=SYMBOL):
    return (f'<path d="{d}"{paint_attr(paint, "stroke", width)} stroke-linecap="round" stroke-linejoin="round"/>')


def chevron(direction, size=14, paint=(TEXT, 1)):
    c = size / 2
    a = size * 0.18
    pts = {"down": f"M{c - 2 * a},{c - a} L{c},{c + a} L{c + 2 * a},{c - a}",
           "up": f"M{c - 2 * a},{c + a} L{c},{c - a} L{c + 2 * a},{c + a}",
           "left": f"M{c + a},{c - 2 * a} L{c - a},{c} L{c + a},{c + 2 * a}",
           "right": f"M{c - a},{c - 2 * a} L{c + a},{c} L{c - a},{c + 2 * a}"}[direction]
    return stroke_path(pts, paint)


CONFIG_SYMBOLS = {
    "menu": "M4,5 H12 M4,8 H12 M4,11 H12",
    "configure": "M8,5.5 A2.5,2.5 0 1 0 8,10.5 A2.5,2.5 0 1 0 8,5.5 Z M8,2 V3.5 M8,12.5 V14 M2,8 H3.5 M12.5,8 H14 "
                 "M3.8,3.8 L4.8,4.8 M11.2,11.2 L12.2,12.2 M3.8,12.2 L4.8,11.2 M11.2,4.8 L12.2,3.8",
    "rotate": "M12.5,8 A4.5,4.5 0 1 1 10.5,4.2 M10.5,1.8 V4.4 H13",
    "move": "M8,2 V14 M2,8 H14 M6,4 L8,2 L10,4 M6,12 L8,14 L10,12 M4,6 L2,8 L4,10 M12,6 L14,8 L12,10",
    "size-vertical": "M8,2 V14 M5.5,4.5 L8,2 L10.5,4.5 M5.5,11.5 L8,14 L10.5,11.5",
    "size-horizontal": "M2,8 H14 M4.5,5.5 L2,8 L4.5,10.5 M11.5,5.5 L14,8 L11.5,10.5",
    "size-diagonal-tr2bl": "M13,3 L3,13 M9,3 H13 V7 M3,9 V13 H7",
    "size-diagonal-tl2br": "M3,3 L13,13 M3,7 V3 H7 M9,13 H13 V9",
    "maximize": "M4,10 L8,6 L12,10",
    "unmaximize": "M4,6 L8,10 L12,6",
    "status": "M8,2.5 A5.5,5.5 0 1 0 8,13.5 A5.5,5.5 0 1 0 8,2.5 Z M8,5 V8.5 M8,11 V11.2",
    "collapse": "M4,10 L8,6 L12,10",
    "return-to-source": "M6,4 L2.5,7.5 L6,11 M2.5,7.5 H10 A3.5,3.5 0 0 1 10,14.5",
    "restore": "M3,6 H10 V13 H3 Z M6,3 H13 V10",
    "help": "M6,6 A2,2 0 1 1 8,8 V9.5 M8,12 V12.2 M8,2.5 A5.5,5.5 0 1 0 8,13.5 A5.5,5.5 0 1 0 8,2.5 Z",
    "delete": "M3,4.5 H13 M6.5,4.5 V3 H9.5 V4.5 M4.5,4.5 L5.2,13.5 H10.8 L11.5,4.5",
    "add": "M8,3 V13 M3,8 H13",
    "remove": "M3,8 H13",
    "close": "M4,4 L12,12 M12,4 L4,12",
    "showbackground": "M2.5,3.5 H13.5 V12.5 H2.5 Z M2.5,10.5 L6,7 L9,10 L11,8 L13.5,10.5",
}


def symbol(doc, name, d, size=16):
    scale = size / 16
    body = f'<g transform="scale({fmt(scale)})">{stroke_path(d, width=SYMBOL / scale)}</g>' if scale != 1 else stroke_path(d)
    doc.element(name, size, size, body)


def circle(cx, cy, r, paint, kind="fill", width=None):
    return f'<circle cx="{fmt(cx)}" cy="{fmt(cy)}" r="{fmt(r)}"{paint_attr(paint, kind, width)}/>'


def soft_circle(doc, name, size, radius, strength=0.18):
    """A round soft shadow, a radial gradient."""
    c = size / 2
    gid = doc.gradient("radial", f'cx="{c}" cy="{c + 1}" r="{c}"',
                       [(0, strength), (radius / c, strength * 0.8), (1, 0)])
    doc.element(name, size, size, f'<circle cx="{c}" cy="{c + 1}" r="{c}" fill="url(#{gid})"/>')


# The files.

def build_files():
    files = {}

    # Panels and dialogs: the Alt+Tab switcher, on-screen messages, popups.
    for variant, opacity in (("", 0.90), ("solid/", 1.0), ("translucent/", 0.74)):
        files[f"{variant}dialogs/background.svgz"] = surface_file(12, opacity, 10)
        files[f"{variant}widgets/tooltip.svgz"] = surface_file(10, opacity, 8)
        files[f"{variant}widgets/panel-background.svgz"] = surface_file(12, opacity, 6, extra=thick(10))
    # Without compositing nothing is translucent and there are no shadows.
    files["opaque/dialogs/background.svgz"] = surface_file(12, 1.0, 10, shadow=False, insets=False)
    files["opaque/widgets/tooltip.svgz"] = surface_file(10, 1.0, 8, shadow=False, insets=False)
    files["opaque/widgets/panel-background.svgz"] = surface_file(12, 1.0, 6, shadow=False, insets=False, extra=thick(10))

    def background(opacity, blurred=False):
        doc = Doc()
        doc.frame("", glass(opacity, 12), 12)
        mask(doc, "mask", 12, 12)
        doc.element("toolbutton-pressed-center", 4, 4, f'<rect width="4" height="4"{paint_attr((TEXT, PRESSED))}/>')
        doc.hint("hint-stretch-borders", 4, 4)
        doc.hint("hint-tile-center", 4, 4)
        doc.margins("", 12)
        doc.margins("", 0, kind="inset")
        doc.shadow("shadow", 12, 12)
        doc.margins("shadow", 0, kind="inset")
        if blurred:
            doc.frame("blurred", glass(0.62, 12), 12)
            mask(doc, "blurred-mask", 12, 12)
            doc.margins("blurred", 12)
            doc.margins("blurred", 0, kind="inset")
        return doc

    # The tiles editor's panel and on-screen frames.
    files["widgets/background.svgz"] = background(0.90)
    files["solid/widgets/background.svgz"] = background(1.0)
    files["translucent/widgets/background.svgz"] = background(0.74, blurred=True)

    # The snap outline (KWin's outline/plasma): a clear pane with a
    # hairline, where the window will go.
    doc = Doc()
    doc.frame("", [("fill", (SURFACE, 0.40), 0, 12), ("stroke", (TEXT, 0.22), 1, 0, 12),
                   ("highlight", ("#FFFFFF", HIGHLIGHT_EDGE), 1, 11)], 12)
    doc.hint("hint-tile-center", 4, 4)
    doc.margins("", 6)
    doc.margins("", 0, kind="inset")
    doc.shadow("shadow", 12, 12)
    doc.margins("shadow", 0, kind="inset")
    files["widgets/translucentbackground.svgz"] = doc

    # Buttons: a quiet raised surface, hover and pressed as tints, the
    # accent only for the keyboard focus ring.
    doc = Doc()
    r = 12
    doc.shadow("shadow", 2, r, SMALL_SHADOW)
    doc.frame("normal", [("fill", (BUTTON, 1), 0, r), ("stroke", (TEXT, HAIRLINE), 1, 0, r)], r)
    doc.margins("normal", 6, 10)
    mask(doc, "mask-normal", r, r)
    doc.frame("hover", [("fill", (TEXT, 0.05), 0, r), ("stroke", (TEXT, 0.16), 1, 0, r)], r)
    doc.margins("hover", 0)
    doc.frame("pressed", [("fill", (BUTTON, 1), 0, r), ("fill", (TEXT, PRESSED), 0, r),
                          ("stroke", (TEXT, HAIRLINE), 1, 0, r)], r)
    doc.margins("pressed", 6, 10)
    doc.frame("focus", ring((FOCUS, 1), 2, r + 2), r + 2)
    doc.margins("focus", 2)
    doc.frame("toolbutton-hover", plain((TEXT, HOVER), r), r)
    doc.margins("toolbutton-hover", 4, 6)
    doc.frame("toolbutton-pressed", plain((TEXT, PRESSED), r), r)
    doc.margins("toolbutton-pressed", 4, 6)
    doc.frame("toolbutton-focus", ring((FOCUS, 1), 2, r), r)
    doc.margins("toolbutton-focus", 2)
    files["widgets/button.svgz"] = doc

    # Round action buttons, at the sizes Plasma asks for.
    doc = Doc()
    for size in (16, 22, 24, 32):
        prefix = "" if size == 32 else f"{size}-{size}-"
        c = size / 2
        doc.element(f"{prefix}normal", size, size, circle(c, c, c - 0.5, (BUTTON, 1)) + circle(c, c, c - 0.5, (TEXT, HAIRLINE), "stroke", 1))
        doc.element(f"{prefix}hover", size, size, circle(c, c, c - 0.5, (TEXT, HOVER)))
        doc.element(f"{prefix}pressed", size, size, circle(c, c, c - 0.5, (TEXT, PRESSED)))
        doc.element(f"{prefix}focus", size, size, circle(c, c, c - 1, (FOCUS, 1), "stroke", 2))
    files["widgets/actionbutton.svgz"] = doc

    # The small add, remove and open badges over icons.
    doc = Doc()
    marks = {"add": "M8,4.5 V11.5 M4.5,8 H11.5", "remove": "M4.5,8 H11.5", "open": "M6.5,4.5 L10,8 L6.5,11.5"}
    for name, d in marks.items():
        for state, ground in (("normal", 0.70), ("hover", 0.85), ("pressed", 1.0)):
            doc.element(f"{name}-{state}", 16, 16, circle(8, 8, 7.5, (SURFACE, ground)) + circle(8, 8, 7.5, (TEXT, HAIRLINE), "stroke", 1)
                        + stroke_path(d))
    files["widgets/action-overlays.svgz"] = doc

    doc = Doc()
    for direction in ("down", "left", "up", "right"):
        doc.element(f"{direction}-arrow", 14, 14, chevron(direction))
    files["widgets/arrows.svgz"] = doc

    doc = Doc()
    doc.element("checkbox", 16, 16, stroke_path("M4,8.5 L7,11.5 L12.5,5", width=2))
    doc.element("radiobutton", 16, 16, circle(8, 8, 3.5, (TEXT, 1)))
    files["widgets/checkmarks.svgz"] = doc

    doc = Doc()
    c = 8
    doc.element("normal", 16, 16, circle(c, c, 7.5, (BUTTON, 1)) + circle(c, c, 7.5, (TEXT, 0.16), "stroke", 1))
    doc.element("hover", 16, 16, circle(c, c, 7.5, (TEXT, 0.30), "stroke", 1))
    doc.element("checked", 16, 16, circle(c, c, 8, (ACCENT, 1)))
    doc.element("focus", 20, 20, circle(10, 10, 9, (FOCUS, 1), "stroke", 2))
    doc.element("symbol", 6, 6, circle(3, 3, 3, (ON_ACCENT, 1)))
    doc.hint("hint-size", 16, 16)
    soft_circle(doc, "shadow", 22, 8, 0.12)
    files["widgets/radiobutton.svgz"] = doc

    # Fields: the content ground, a hairline, an accent ring with the
    # keyboard. Search fields are close to pills.
    doc = Doc()
    r = 14
    doc.frame("base", [("fill", (VIEW, 1), 0, r), ("stroke", (TEXT, 0.12), 1, 0, r)], r)
    doc.margins("base", 6, 10)
    doc.frame("hover", ring((TEXT, 0.24), 1, r), r)
    doc.margins("hover", 0)
    doc.frame("focus", ring((FOCUS, 1), 1.5, r), r)
    doc.margins("focus", 0)
    doc.frame("focusframe", ring((FOCUS, 1), 2, r + 2), r + 2)
    doc.margins("focusframe", 2)
    doc.hint("hint-tile-center", 4, 4)
    doc.hint("hint-focus-over-base", 4, 4)
    files["widgets/lineedit.svgz"] = doc

    # List rows: hover and press are tints, sections a faint ground.
    doc = Doc()
    r = 6
    doc.frame("normal", plain(None, r), r)
    doc.margins("normal", 6)
    doc.frame("hover", plain((TEXT, HOVER), r), r)
    doc.frame("pressed", plain((TEXT, PRESSED), r), r)
    doc.margins("pressed", 6)
    doc.frame("section", plain((TEXT, 0.04), r), r)
    doc.margins("section", 6)
    doc.element("separator", 40, 1, f'<rect width="40" height="1"{paint_attr((TEXT, SEPARATOR))}/>')
    doc.hint("hint-tile-center", 4, 4)
    files["widgets/listitem.svgz"] = doc

    # View items, the current window of the Alt+Tab switcher among them
    # (KWin draws it with "hover"): the selection is a tint of the accent.
    doc = Doc()
    r = 8
    doc.frame("normal", plain(None, r), r)
    doc.frame("hover", plain((ACCENT, TINT), r, (ACCENT, 0.40)), r)
    doc.frame("selected", plain((ACCENT, TINT), r), r)
    doc.frame("selected+hover", plain((ACCENT, 0.30), r, (ACCENT, 0.45)), r)
    doc.hint("hint-tile-center", 4, 4)
    files["widgets/viewitem.svgz"] = doc

    doc = Doc()
    r = 6
    doc.frame("normal", plain(None, r), r)
    doc.frame("hover", plain((TEXT, HOVER), r), r)
    doc.frame("pressed", plain((TEXT, PRESSED), r), r)
    for state in ("normal", "hover", "pressed"):
        doc.margins(state, 6, 8)
    files["widgets/menubaritem.svgz"] = doc

    # Frames around content.
    doc = Doc()
    r = 8
    doc.frame("plain", plain(None, r, (TEXT, HAIRLINE)), r)
    doc.frame("sunken", plain((VIEW, 1), r, (TEXT, HAIRLINE)), r)
    doc.frame("raised", plain((SURFACE, 1), r, (TEXT, HAIRLINE)), r)
    for state in ("plain", "sunken", "raised"):
        doc.margins(state, 6)
    doc.element("border-bottomleft", r, r)
    doc.hint("hint-tile-center", 4, 4)
    files["widgets/frame.svgz"] = doc

    doc = Doc()
    doc.frame("border", plain(None, 8, (TEXT, HAIRLINE)), 8)
    files["widgets/scrollwidget.svgz"] = doc

    doc = Doc()
    doc.element("horizontal-line", 1, 1, f'<rect width="1" height="1"{paint_attr((TEXT, SEPARATOR))}/>')
    doc.element("vertical-line", 1, 1, f'<rect width="1" height="1"{paint_attr((TEXT, SEPARATOR))}/>')
    files["widgets/line.svgz"] = doc

    # Tabs: the current one is a raised segment.
    doc = Doc()
    r = 6
    for edge in ("north", "south", "east", "west"):
        doc.frame(f"{edge}-active-tab", plain((TEXT, 0.10), r), r)
        doc.margins(f"{edge}-active-tab", 6, 8)
    doc.hint("hint-tile-center", 4, 4)
    files["widgets/tabbar.svgz"] = doc

    # The desktops of the desktop-change message.
    doc = Doc()
    r = 4
    doc.frame("normal", plain((TEXT, 0.06), r, (TEXT, 0.14)), r)
    doc.frame("hover", plain((TEXT, 0.12), r, (TEXT, 0.20)), r)
    doc.frame("active", plain((ACCENT, 0.28), r, (ACCENT, 1)), r)
    doc.hint("hint-tile-center", 4, 4)
    files["widgets/pager.svgz"] = doc

    # Sliders: a pill track, the accent for the value, a light knob.
    doc = Doc()
    r = 3
    doc.frame("groove", plain((TEXT, 0.18), r), r)
    doc.frame("groove-highlight", plain((ACCENT, 1), r), r)
    knob = circle(10, 10, 8.5, ("#FFFFFF", 1)) + circle(10, 10, 8.5, ("#000000", 0.14), "stroke", 1)
    for direction in ("horizontal", "vertical"):
        doc.element(f"{direction}-slider-handle", 20, 20, knob)
        doc.element(f"{direction}-slider-hover", 20, 20, circle(10, 10, 9, (TEXT, 0.22), "stroke", 1))
        doc.element(f"{direction}-slider-focus", 24, 24, circle(12, 12, 11, (FOCUS, 1), "stroke", 2))
        soft_circle(doc, f"{direction}-slider-shadow", 26, 9, 0.16)
    doc.hint("hint-handle-size", 20, 20)
    doc.hint("hint-tile-center", 4, 4)
    files["widgets/slider.svgz"] = doc

    # Scroll bars: a thin pill, no groove.
    doc = Doc()
    r = 3
    for direction in ("vertical", "horizontal"):
        doc.frame(f"background-{direction}", plain(None, r), r)
        doc.margins(f"background-{direction}", 1, kind="inset")
    doc.frame("slider", plain((TEXT, 0.32), r), r)
    doc.margins("slider", 1, kind="inset")
    doc.frame("mouseover-slider", plain((TEXT, 0.50), r), r)
    doc.margins("mouseover-slider", 1, kind="inset")
    doc.hint("hint-scrollbar-size", 8, 8)
    doc.hint("hint-tile-center", 4, 4)
    files["widgets/scrollbar.svgz"] = doc

    # Switches: grey when off, the accent when on, a light knob.
    doc = Doc()
    h = 22
    hr = h / 2
    for state, paint in (("inactive", (TEXT, 0.20)), ("active", (ACCENT, 1))):
        left = f'<path d="M{hr},0 A{hr},{hr} 0 0 0 {hr},{h} Z"{paint_attr(paint)}/>'
        right = f'<path d="M0,0 A{hr},{hr} 0 0 1 0,{h} Z"{paint_attr(paint)}/>'
        doc.element(f"{state}-left", hr, h, left)
        doc.element(f"{state}-right", hr, h, right)
        doc.element(f"{state}-center", 4, h, f'<rect width="4" height="{h}"{paint_attr(paint)}/>')
    doc.hint("hint-bar-size", 38, h)
    doc.hint("hint-stretch-borders", 4, 4)
    knob = circle(11, 11, 9, ("#FFFFFF", 1)) + circle(11, 11, 9, ("#000000", 0.10), "stroke", 0.5)
    doc.element("handle", 22, 22, knob)
    doc.element("handle-hover", 22, 22, knob)
    doc.element("handle-pressed", 22, 22, circle(11, 11, 9, ("#F2F2F2", 1)) + circle(11, 11, 9, ("#000000", 0.14), "stroke", 0.5))
    doc.element("handle-focus", 26, 26, circle(13, 13, 12, (FOCUS, 1), "stroke", 2))
    soft_circle(doc, "handle-shadow", 28, 9, 0.18)
    files["widgets/switch.svgz"] = doc

    # Progress and meters.
    for orientation in ("horizontal", "vertical"):
        doc = Doc()
        r = 3
        doc.frame("bar-inactive", plain((TEXT, 0.18), r), r)
        doc.frame("bar-active", plain((ACCENT, 1), r), r)
        doc.hint("hint-bar-size", 6, 6)
        doc.hint("hint-tile-center", 4, 4)
        files[f"widgets/bar_meter_{orientation}.svgz"] = doc

    # The busy indicator: an open ring.
    doc = Doc()
    for name, size in (("busywidget", 36), ("22-22-busywidget", 22), ("16-16-busywidget", 16)):
        c = size / 2
        w = max(1.5, size / 12)
        rr = c - w
        doc.element(name, size, size, circle(c, c, rr, (TEXT, 0.18), "stroke", w)
                    + f'<path d="M{fmt(c)},{fmt(c - rr)} A{fmt(rr)},{fmt(rr)} 0 0 1 {fmt(c + rr)},{fmt(c)}"'
                      f'{paint_attr((TEXT, 0.9), "stroke", w)} stroke-linecap="round"/>')
    doc.element("stopped", 36, 36, circle(18, 18, 15, (TEXT, 0.18), "stroke", 3))
    doc.hint("hint-rotation-angle", 4, 4)
    files["widgets/busywidget.svgz"] = doc

    doc = Doc()
    for name, d in CONFIG_SYMBOLS.items():
        symbol(doc, name, d)
    files["widgets/configuration-icons.svgz"] = doc

    doc = Doc()
    doc.element("event", 16, 16, circle(8, 13, 1.75, (ACCENT, 1)))
    files["widgets/calendar.svgz"] = doc

    # The analog clock of the date and time settings. Hands point down
    # from their pivot at (width / 2, width / 2), as Plasma turns them.
    doc = Doc()
    face = circle(100, 100, 96, (SURFACE, 1)) + circle(100, 100, 96, (TEXT, HAIRLINE), "stroke", 1)
    for hour in range(12):
        a = math.radians(hour * 30)
        long = hour % 3 == 0
        r1, r2 = (78, 88) if long else (82, 88)
        face += (f'<line x1="{fmt(100 + r1 * math.sin(a))}" y1="{fmt(100 - r1 * math.cos(a))}" '
                 f'x2="{fmt(100 + r2 * math.sin(a))}" y2="{fmt(100 - r2 * math.cos(a))}"'
                 f'{paint_attr((TEXT, 0.9 if long else 0.45), "stroke", 3 if long else 1.5)} stroke-linecap="round"/>')
    doc.element("ClockFace", 200, 200, face)

    def hand(name, width, length, paint):
        c = width / 2
        doc.element(name, width, length, f'<rect x="{fmt(c - width / 4)}" y="0" width="{fmt(width / 2)}" height="{fmt(length)}" '
                                         f'rx="{fmt(width / 4)}"{paint_attr(paint)}/>')

    hand("HourHand", 10, 56, (TEXT, 1))
    hand("HourHandShadow", 10, 56, ("#000000", 0.12))
    hand("MinuteHand", 8, 80, (TEXT, 1))
    hand("MinuteHandShadow", 8, 80, ("#000000", 0.12))
    hand("SecondHand", 4, 86, (ACCENT, 1))
    hand("SecondHandShadow", 4, 86, ("#000000", 0.10))
    doc.element("HandCenterScrew", 10, 10, circle(5, 5, 4, (TEXT, 1)) + circle(5, 5, 1.5, (SURFACE, 1)))
    doc.element("Glass", 200, 200)
    doc.hint("hint-hands-shadow-offset-to-south", 2, 1)
    files["widgets/clock.svgz"] = doc

    # The screen in the screen edge and touch screen settings.
    doc = Doc()
    r = 8
    doc.frame("", [("fill", ("#1C1C1E", 1), 0, r), ("stroke", (TEXT, 0.22), 1, 0, r)], r)
    doc.element("glass", 190, 124)
    doc.element("base", 100, 30, f'<path d="M35,0 H65 L70,22 H30 Z"{paint_attr((TEXT, 0.35))}/>'
                                 f'<rect x="20" y="22" width="60" height="6" rx="3"{paint_attr((TEXT, 0.45))}/>')
    doc.hint("hint-stretch-borders", 4, 4)
    files["widgets/monitor.svgz"] = doc

    # The screen edge glow: the accent, fading outwards from a lit centre.
    doc = Doc()
    s = 12
    glow = [(0, 0.85), (0.45, 0.35), (1, 0)]
    corner = doc.gradient("radial", f'cx="{s}" cy="{s}" r="{s}" fx="{s}" fy="{s}"', glow, ACCENT)
    edge = doc.gradient("linear", f'x1="0" y1="{s}" x2="0" y2="0"', glow, ACCENT)
    for piece, t in TRANSFORMS(s).items():
        gid = edge if piece in ("top", "bottom", "left", "right") else corner
        body = f'<rect width="{s}" height="{s}" fill="url(#{gid})"/>'
        if t:
            body = f'<g transform="{t}">{body}</g>'
        doc.element(piece, s, s, body)
    doc.element("center", s, s, f'<rect width="{s}" height="{s}"{paint_attr((ACCENT, 0.85))}/>')
    doc.hint("hint-glow-radius", 6, 6)
    doc.hint("hint-tile-center", 4, 4)
    files["widgets/glowbar.svgz"] = doc

    # Toolbars and plasmoid headings: a ground with a separator.
    doc = Doc()
    doc.frame("", [("fill", (TEXT, 0), 0, 0), ("stroke", (TEXT, 0), 1, 0, 0)], 4)
    doc.margins("", 4)
    doc.hint("hint-tile-center", 4, 4)
    files["widgets/toolbar.svgz"] = doc

    doc = Doc()
    doc.frame("header", [("fill", (SURFACE, 0), 0, 0)], 6)
    doc.frame("footer", [("fill", (SURFACE, 0), 0, 0)], 6)
    doc.margins("", 6)
    doc.hint("hint-stretch-borders", 4, 4)
    files["widgets/plasmoidheading.svgz"] = doc

    # Plasma's panel: task buttons, picker, dragger, panel controls,
    # margins, notes, media and meters. Our shell draws its own; these
    # only keep the style complete.
    doc = Doc()
    r = 6
    looks = {"normal": None, "hover": (TEXT, HOVER), "focus": (TEXT, PRESSED), "attention": (NEGATIVE, 0.26),
             "minimized": (TEXT, 0.03), "progress": (ACCENT, 0.30)}
    for state, paint in looks.items():
        for edge in ("", "north-", "west-", "east-"):
            doc.frame(f"{edge}{state}", plain(paint, r), r)
    doc.margins("normal", 4)
    doc.frame("group-expander", plain(None, 0), 4, pieces=("top", "bottom", "left", "right"))
    files["widgets/tasks.svgz"] = doc

    doc = Doc()
    doc.frame("", glass(1.0, 6, highlight=False), 6)
    mask(doc, "mask", 6, 6)
    doc.hint("hint-stretch-borders", 4, 4)
    doc.margins("", 2)
    files["widgets/picker.svgz"] = doc

    doc = Doc()
    doc.frame("", plain((TEXT, 0.12), 4), 4, pieces=("top", "bottom", "center"))
    doc.frame("background-vertical", plain((TEXT, 0.12), 4), 4, pieces=("top", "topleft", "topright"))
    doc.hint("hint-stretch-borders", 4, 4)
    doc.hint("hint-preferred-icon-size", 16, 16)
    doc.hint("hint-left-margin", 2, 2)
    doc.hint("hint-right-margin", 2, 2)
    doc.hint("hint-top-margin", 2, 4)
    doc.hint("hint-bottom-margin", 2, 4)
    files["widgets/dragger.svgz"] = doc

    doc = Doc()
    for edge, pieces in (("south", ("center", "bottom", "top")), ("north", ("center", "bottom", "top")),
                         ("west", ("center", "left", "right")), ("east", ("center", "left", "right"))):
        doc.frame(edge, plain((SURFACE, 1), 0, (TEXT, HAIRLINE)), 4, pieces=pieces)
        horizontal = edge in ("south", "north")
        w, h = (36, 15) if horizontal else (15, 36)
        for name in ("maxslider", "minslider"):
            doc.element(f"{edge}-{name}", w, h, f'<rect x="0.5" y="0.5" width="{w - 1}" height="{h - 1}" rx="3"'
                                               f'{paint_attr((BUTTON, 1))}/>'
                                               f'<rect x="0.5" y="0.5" width="{w - 1}" height="{h - 1}" rx="3"'
                                               f'{paint_attr((TEXT, 0.3), "stroke", 1)}/>')
        w, h = (28, 19) if horizontal else (19, 28)
        doc.element(f"{edge}-offsetslider", w, h, f'<rect x="0.5" y="0.5" width="{w - 1}" height="{h - 1}" rx="3"'
                                                 f'{paint_attr((ACCENT, 1))}/>')
    doc.element("vertical-centerindicator", 42, 1, f'<rect width="42" height="1"{paint_attr((TEXT, 0.4))}/>')
    doc.element("horizontal-centerindicator", 1, 42, f'<rect width="1" height="42"{paint_attr((TEXT, 0.4))}/>')
    doc.hint("hint-tile-center", 4, 4)
    files["widgets/containment-controls.svgz"] = doc

    doc = Doc()
    doc.frame("", plain((ACCENT, 0.30), 4), 4, pieces=("topleft", "topright", "bottomleft", "bottomright"))
    doc.element("fill", 4, 4, f'<rect width="4" height="4"{paint_attr((ACCENT, 0.30))}/>')
    files["widgets/margins-highlight.svgz"] = doc

    doc = Doc()
    r = 8
    doc.frame("picture", plain((SURFACE, 1), r, (TEXT, HAIRLINE)), r)
    doc.frame("picture-selected", plain((ACCENT, TINT), r, (ACCENT, 1)), r)
    doc.frame("focus", ring((FOCUS, 1), 2, r), r, pieces=("left", "bottomleft", "topleft"))
    doc.margins("picture", 9)
    doc.margins("picture-selected", 9)
    doc.hint("hint-tile-center", 4, 4)
    files["widgets/media-delegate.svgz"] = doc

    doc = Doc()
    note_colours = {"yellow": "#F4D35E", "green": "#8FD694", "red": "#F28B82", "blue": "#8AB4F8", "white": "#FAFAFA",
                    "pink": "#F7A8C8", "orange": "#F6B26B", "black": "#2C2C2E"}
    for name, colour in note_colours.items():
        doc.element(f"{name}-notes", 300, 300, f'<rect width="300" height="300" rx="12"{paint_attr((colour, 1))}/>')
    doc.element("transluscent-notes", 300, 300, f'<rect width="300" height="300" rx="12"{paint_attr((SURFACE, 0.6))}/>')
    files["widgets/notes.svgz"] = doc

    doc = Doc()
    doc.element("background", 100, 80, f'<path d="M8,72 A42,42 0 1 1 92,72"{paint_attr((TEXT, 0.18), "stroke", 6)} stroke-linecap="round"/>')
    doc.element("label0", 100, 12)
    doc.element("label1", 78, 11)
    doc.element("pointer", 12, 40, f'<rect x="4.5" y="0" width="3" height="40" rx="1.5"{paint_attr((TEXT, 1))}/>')
    doc.element("pointer-shadow", 7, 36, f'<rect x="2" y="0" width="3" height="36" rx="1.5"{paint_attr(("#000000", 0.12))}/>')
    doc.element("rotateminmax", 360, 90)
    doc.element("rotatecenter", 9, 9, circle(4.5, 4.5, 4.5, (TEXT, 1)))
    doc.element("foreground", 5, 5, circle(2.5, 2.5, 2.5, (SURFACE, 1)))
    files["widgets/analog_meter.svgz"] = doc

    # KDE's wordmark has no place here: the element exists, empty.
    doc = Doc()
    doc.element("brilliant", 80, 15)
    files["widgets/branding.svgz"] = doc

    doc = Doc()
    doc.element("plot-background", 4, 4)
    files["widgets/plot-background.svgz"] = doc

    return files


def plasmarc():
    # Neutral glass (section 6.6): KWin blurs behind Plasma's dialogs but
    # adds no contrast or saturation; the opacity of the surfaces is fixed
    # by the style.
    return """[ContrastEffect]
enabled=false

[BlurBehindEffect]
enabled=true

[AdaptiveTransparency]
enabled=false
"""


def metadata(style_id, name):
    return {
        "KPlugin": {
            "Authors": [{"Email": "selvara-os@users.noreply.github.com", "Name": name}],
            "Category": "",
            "Description": f"The style of {name}, light and dark",
            "EnabledByDefault": True,
            "Id": style_id,
            "License": "GPL-3.0-or-later",
            "Name": name,
            "Version": "1.0",
        },
        "X-Plasma-API": "5.0",
    }


def main():
    if len(sys.argv) != 4:
        sys.exit("usage: plasma-style.py ID NAME OUTPUT_DIR")
    style_id, name, out = sys.argv[1], sys.argv[2], Path(sys.argv[3])
    root = out / style_id
    for path, doc in build_files().items():
        doc.write(root / path)
    (root / "metadata.json").write_text(json.dumps(metadata(style_id, name), indent=4) + "\n", encoding="utf-8")
    (root / "plasmarc").write_text(plasmarc(), encoding="utf-8")


if __name__ == "__main__":
    main()
