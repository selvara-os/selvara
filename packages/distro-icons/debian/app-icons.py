#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Draws the icons of the @DISTRO_NAME@ system apps (docs/beta1-spec.md 9.1).

Usage: app-icons.py THEMES_DIR [PREVIEW_DIR]

Every icon is a clean geometric symbol in the app's colour on a 1024 grid,
with no tile behind it: the shell draws a highlight behind the icon when
the pointer is over it or the app is active. The same file serves every
size, so the symbols are drawn with strokes and shapes that stay readable
at 16 pixels. The light and the dark theme get the same symbols.

Only gradients, paths and opacity are used: Qt's SVG renderer, which
draws the icons, has no filters. With PREVIEW_DIR the icons are also
written there as flat files, for checking.
"""

import math
import sys
from pathlib import Path

GRID = 1024
SYMBOL_SCALE = 1.42
CENTRE = GRID / 2


def ink_gradient(name, top, bottom):
    return (f'<linearGradient id="{name}" gradientUnits="userSpaceOnUse" x1="0" y1="240" x2="0" y2="790">'
            f'<stop offset="0" stop-color="{top}"/><stop offset="1" stop-color="{bottom}"/></linearGradient>')


def icon(symbol, colour):
    """The whole icon: the symbol alone, on a transparent canvas, scaled up
    so that it fills the grid the way a symbol on a tile used to. It paints
    with url(#ink) (the app's colour as a gradient) and url(#inkLight) (a
    lighter tint of it). The shell draws a highlight behind it when the
    pointer is over it or the app is active."""
    top, bottom = colour
    parts = [
        f'<svg xmlns="http://www.w3.org/2000/svg" width="{GRID}" height="{GRID}" viewBox="0 0 {GRID} {GRID}">',
        "<defs>",
        # In the grid's own units: a straight line has no height of its
        # own for a gradient to span.
        ink_gradient("ink", top, bottom),
        ink_gradient("inkLight", mix(top, "#FFFFFF", 0.55), mix(bottom, "#FFFFFF", 0.45)),
        "</defs>",
        f'<g transform="translate({CENTRE:g} {CENTRE:g}) scale({SYMBOL_SCALE}) translate({-CENTRE:g} {-CENTRE:g})">',
        symbol,
        "</g>",
        "</svg>",
    ]
    return "\n".join(parts) + "\n"


def mix(a, b, t):
    """a moved towards b by t."""
    ca = [int(a[i:i + 2], 16) for i in (1, 3, 5)]
    cb = [int(b[i:i + 2], 16) for i in (1, 3, 5)]
    return "#" + "".join(f"{round(x + (y - x) * t):02X}" for x, y in zip(ca, cb))


def line(points, width=56, colour="url(#ink)", close=False):
    d = "M" + " L".join(f"{x},{y}" for x, y in points) + (" Z" if close else "")
    return (f'<path d="{d}" fill="none" stroke="{colour}" stroke-width="{width}" '
            'stroke-linecap="round" stroke-linejoin="round"/>')


def rounded(x, y, w, h, r, fill="url(#ink)", stroke=None, width=0):
    if stroke:
        return (f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="{r}" fill="none" stroke="{stroke}" '
                f'stroke-width="{width}" stroke-linejoin="round"/>')
    return f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="{r}" fill="{fill}"/>'


def gear():
    """Eight rounded teeth around a ring."""
    teeth = 8
    outer, inner = 268, 206
    points = []
    for i in range(teeth * 4):
        angle = 2 * math.pi * i / (teeth * 4) - math.pi / 2
        radius = outer if i % 4 in (1, 2) else inner
        points.append((CENTRE + radius * math.cos(angle), CENTRE + radius * math.sin(angle)))
    d = "M" + " L".join(f"{x:.1f},{y:.1f}" for x, y in points) + " Z"
    hole = 92
    ring = (f"M{CENTRE - hole},{CENTRE} a{hole},{hole} 0 1,0 {2 * hole},0 a{hole},{hole} 0 1,0 {-2 * hole},0 Z")
    return (f'<path d="{d} {ring}" fill="url(#ink)" fill-rule="evenodd" stroke="url(#ink)" '
            'stroke-width="34" stroke-linejoin="round"/>')


def folder():
    return "".join([
        f'<path d="M262,330 a40,40 0 0 1 40,-40 h150 a40,40 0 0 1 32,16 l34,44 h220 a40,40 0 0 1 40,40 v40 H262 Z" fill="url(#ink)"/>',
        rounded(262, 386, 500, 348, 44, "url(#ink)"),
        rounded(262, 452, 500, 282, 44, "url(#inkLight)"),
    ])


def terminal():
    return "".join([
        line([(320, 384), (448, 512), (320, 640)], 64),
        line([(520, 660), (704, 660)], 64),
    ])


def store():
    return "".join([
        f'<path d="M420,420 V380 a92,92 0 0 1 184,0 V420" fill="none" stroke="url(#ink)" stroke-width="52" stroke-linecap="round"/>',
        f'<path d="M296,420 H728 a26,26 0 0 1 26,29 L728,716 a56,56 0 0 1 -56,50 H352 a56,56 0 0 1 -56,-50 L270,449 A26,26 0 0 1 296,420 Z" fill="url(#ink)"/>',
        line([(430, 588), (494, 652), (604, 538)], 54, "#FFFFFF"),
    ])


def preview():
    return "".join([
        '<g transform="rotate(-6 470 470)">',
        rounded(250, 290, 440, 340, 48, stroke="url(#ink)", width=52),
        f'<path d="M290,600 L390,486 a24,24 0 0 1 36,0 L520,592" fill="none" stroke="url(#ink)" stroke-width="44" stroke-linecap="round" stroke-linejoin="round"/>',
        '<circle cx="574" cy="398" r="40" fill="url(#ink)"/>',
        "</g>",
        '<circle cx="624" cy="626" r="104" fill="none" stroke="url(#inkLight)" stroke-width="40"/>',
        '<circle cx="624" cy="626" r="104" fill="none" stroke="url(#ink)" stroke-width="28"/>',
        line([(700, 702), (772, 774)], 64),
    ])


def text_editor():
    return "".join([
        rounded(302, 252, 360, 488, 48, stroke="url(#ink)", width=52),
        line([(378, 380), (586, 380)], 40, "url(#inkLight)"),
        line([(378, 470), (586, 470)], 40, "url(#inkLight)"),
        line([(378, 560), (500, 560)], 40, "url(#inkLight)"),
        '<g transform="rotate(40 640 600)">',
        rounded(612, 380, 64, 300, 18, "url(#ink)"),
        f'<path d="M612,686 L676,686 L644,756 Z" fill="url(#ink)"/>',
        "</g>",
    ])


def activity_monitor():
    """A window with the line of a live reading."""
    return "".join([
        rounded(262, 292, 500, 440, 64, stroke="url(#ink)", width=52),
        line([(330, 552), (420, 552), (478, 424), (556, 626), (608, 512), (694, 512)], 48, "url(#inkLight)"),
    ])


def welcome():
    """The sun rising over the horizon: a beginning."""
    rays = []
    for i in range(5):
        angle = math.pi + math.pi * (i + 1) / 6
        x1, y1 = CENTRE + 200 * math.cos(angle), 600 + 200 * math.sin(angle)
        x2, y2 = CENTRE + 264 * math.cos(angle), 600 + 264 * math.sin(angle)
        rays.append(line([(round(x1), round(y1)), (round(x2), round(y2))], 44))
    return "".join([
        f'<path d="M352,600 a160,160 0 0 1 320,0 Z" fill="url(#ink)"/>',
        line([(260, 664), (764, 664)], 52),
        line([(360, 740), (664, 740)], 40, "url(#inkLight)"),
        *rays,
    ])


def installer():
    return "".join([
        line([(512, 262), (512, 492)], 56),
        line([(420, 404), (512, 496), (604, 404)], 56),
        rounded(282, 572, 460, 176, 52, stroke="url(#ink)", width=52),
        '<circle cx="652" cy="660" r="26" fill="url(#ink)"/>',
    ])


def crash_report():
    return "".join([
        rounded(318, 252, 388, 520, 52, stroke="url(#ink)", width=52),
        line([(512, 388), (512, 540)], 60),
        '<circle cx="512" cy="636" r="36" fill="url(#ink)"/>',
    ])


def mail():
    """An envelope: a rounded outline and the flap folding down to its
    middle."""
    return "".join([
        rounded(262, 330, 500, 364, 60, stroke="url(#ink)", width=52),
        line([(300, 382), (512, 560), (724, 382)], 52),
    ])


def rings():
    """Rings (ADR-0464): the rings of a tree trunk, each a little uneven,
    the newest outside, with the pith in the middle."""
    paths = []
    for index, (radius, width, ink) in enumerate([(276, 46, "url(#ink)"), (200, 40, "url(#inkLight)"),
                                                   (128, 36, "url(#ink)")]):
        points = []
        for i in range(96):
            t = 2 * math.pi * i / 96
            wobble = 1 + 0.035 * math.sin(3 * t + index * 1.7) + 0.02 * math.sin(5 * t + index * 0.9)
            points.append(f"{CENTRE + radius * wobble * math.cos(t):.1f},{CENTRE + radius * wobble * math.sin(t):.1f}")
        paths.append(f'<path d="M{" L".join(points)} Z" fill="none" stroke="{ink}" stroke-width="{width}" '
                     'stroke-linejoin="round"/>')
    paths.append(f'<circle cx="{CENTRE}" cy="{CENTRE}" r="44" fill="url(#ink)"/>')
    return "".join(paths)


def migration():
    """Two disks and an arrow going from one to the other."""
    return "".join([
        rounded(236, 366, 220, 292, 44, stroke="url(#ink)", width=48),
        rounded(568, 366, 220, 292, 44, "url(#ink)"),
        line([(462, 512), (562, 512)], 48),
        f'<path d="M520,452 L586,512 L520,572" fill="none" stroke="url(#ink)" stroke-width="48" stroke-linecap="round" stroke-linejoin="round"/>',
    ])


# name: (symbol, (top, bottom) colour). system-file-manager is Files (our
# Dolphin), the terminal icon is the Terminal's (kitty, Alacritty and Konsole
# show it too).
ICONS = {
    "@DISTRO_ID@-settings": (gear, ("#A3AAB4", "#6B737E")),
    "@DISTRO_ID@-store": (store, ("#4FD3A4", "#22A07A")),
    "@DISTRO_ID@-preview": (preview, ("#B192F2", "#7E4FD1")),
    "@DISTRO_ID@-text-editor": (text_editor, ("#F4A65C", "#DB6F22")),
    "@DISTRO_ID@-mail": (mail, ("#6DB9F7", "#2F7CE0")),
    "@DISTRO_ID@-monitor": (activity_monitor, ("#5FD3E0", "#1F8FA8")),
    "@DISTRO_ID@-welcome": (welcome, ("#F7CF5E", "#E0A421")),
    "@DISTRO_ID@-installer": (installer, ("#4FD3A4", "#22A07A")),
    "@DISTRO_ID@-crashreport": (crash_report, ("#F7867D", "#D5413C")),
    "@DISTRO_ID@-rings": (rings, ("#D7A86E", "#A8743A")),
    "@DISTRO_ID@-migration": (migration, ("#7BC8F0", "#2F8FC9")),
    "system-file-manager": (folder, ("#5FB0F6", "#2777D1")),
    "@DISTRO_ID@-terminal": (terminal, ("#5FE3A9", "#21A672")),
    "Alacritty": (terminal, ("#5FE3A9", "#21A672")),
    "alacritty": (terminal, ("#5FE3A9", "#21A672")),
}

# Where each version goes in the icon themes: the scalable folder and the
# fixed sizes, which would otherwise win at small sizes.
THEMES = {"light": "WhiteSur", "dark": "WhiteSur-dark"}
# Other icon themes (Papirus, chosen in the Welcome app) find the light
# version in hicolor, where every theme falls back. Papirus-Dark shares the
# folders of its apps with Papirus (they are links to them), so the dark
# version cannot be written into it: it goes in a theme of its own that
# inherits Papirus-Dark and is looked at first, which the system selects in
# place of Papirus-Dark (ADR-0457).
FALLBACK = "hicolor"
PAPIRUS_DARK = "Papirus-Dark-@DISTRO_NAME@"
FOLDERS = ("scalable", "16", "22", "32")


def own_folder(folder):
    """A folder of the theme we may write into. WhiteSur-dark links some
    of its folders to WhiteSur's (apps/scalable): writing through the link
    would replace the light icons. Such a link becomes a real folder with a
    link to each icon it held, and ours next to them."""
    if folder.is_symlink():
        source = folder.resolve()
        folder.unlink()
        folder.mkdir(parents=True)
        for entry in sorted(source.iterdir()):
            (folder / entry.name).symlink_to(Path("..") / ".." / ".." / source.parent.parent.name / source.parent.name / source.name / entry.name)
    folder.mkdir(parents=True, exist_ok=True)
    return folder


# The icon of plain text files. WhiteSur's is a white page with faint lines,
# which vanishes on a dark ground and looks unfinished next to its green
# spreadsheet and red PDF pages. This one is a full slate page in the same
# style: a rounded sheet with a folded corner and four lines of text. One
# drawing serves both themes (WhiteSur-dark links to WhiteSur's mimes).
TEXT_FILE = """<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64" viewBox="0 0 64 64">
<defs>
<linearGradient id="page" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#8b99ae"/><stop offset="1" stop-color="#5a687e"/></linearGradient>
<linearGradient id="fold" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#e4e9f1"/><stop offset="1" stop-color="#b3bdcc"/></linearGradient>
</defs>
<ellipse cx="32" cy="60.5" rx="18" ry="2" fill="#000" opacity="0.18"/>
<path d="M16 5H37L52 20V56A3 3 0 0 1 49 59H16A3 3 0 0 1 13 56V8A3 3 0 0 1 16 5Z" fill="url(#page)"/>
<path d="M37 5V17A3 3 0 0 0 40 20H52Z" fill="url(#fold)"/>
<g fill="#ffffff" opacity="0.94">
<rect x="19" y="28" width="26" height="3.4" rx="1.7"/>
<rect x="19" y="35.5" width="26" height="3.4" rx="1.7"/>
<rect x="19" y="43" width="26" height="3.4" rx="1.7"/>
<rect x="19" y="50.5" width="16" height="3.4" rx="1.7"/>
</g>
</svg>
"""
TEXT_FILE_FOLDERS = ("scalable", "16", "22")


def text_file_icon(themes):
    """Replaces text-x-generic (text-plain is a link to it, in every size
    and in the @2x folders) in WhiteSur."""
    for folder in TEXT_FILE_FOLDERS:
        path = themes / "WhiteSur" / "mimes" / folder / "text-x-generic.svg"
        if path.parent.is_dir():
            if path.is_symlink():
                path.unlink()
            path.write_text(TEXT_FILE, encoding="utf-8")


# The Trash, empty and full. WhiteSur's is a see-through dark grey bin that
# vanishes on a dark wallpaper, in the Dock as on the desktop. This one has a
# light silver body, which stands out on dark pictures, inside a dark
# outline, which holds it on light ones.
TRASH_HEAD = """<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64" viewBox="0 0 64 64">
<defs>
<linearGradient id="body" x1="0" y1="0" x2="1" y2="0"><stop offset="0" stop-color="#aeb7c4"/><stop offset="0.3" stop-color="#eef1f6"/><stop offset="0.72" stop-color="#d3d9e2"/><stop offset="1" stop-color="#939dac"/></linearGradient>
<linearGradient id="inside" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#333b48"/><stop offset="1" stop-color="#6a7484"/></linearGradient>
<linearGradient id="rim" x1="0" y1="0" x2="1" y2="0"><stop offset="0" stop-color="#c9d0da"/><stop offset="0.4" stop-color="#ffffff"/><stop offset="1" stop-color="#aab3c0"/></linearGradient>
</defs>
<ellipse cx="32" cy="59.6" rx="19" ry="2.6" fill="#000" opacity="0.24"/>
<ellipse cx="32" cy="17" rx="21" ry="5.2" fill="url(#inside)" stroke="#3b4350" stroke-width="1.4"/>
"""
TRASH_BODY = """<path d="M11 17C11 19.9 20.4 22.2 32 22.2S53 19.9 53 17L48.6 54.4C48.1 57.6 41.2 59.5 32 59.5S15.9 57.6 15.4 54.4Z" fill="url(#body)" stroke="#3b4350" stroke-width="1.4" stroke-linejoin="round"/>
<g stroke="#8a94a3" stroke-width="2.2" stroke-linecap="round" fill="none" opacity="0.85">
<path d="M20.6 28.5L22.8 52"/><path d="M28.2 29.8L28.9 53.6"/><path d="M35.8 29.8L35.1 53.6"/><path d="M43.4 28.5L41.2 52"/>
</g>
<path d="M11 17C11 19.9 20.4 22.2 32 22.2S53 19.9 53 17" fill="none" stroke="url(#rim)" stroke-width="2.4" stroke-linecap="round"/>
</svg>
"""
# What was thrown away, standing out of the bin behind its front rim: two
# written pages and a note, which read as files at any size.
TRASH_PAPER = """<g stroke="#3b4350" stroke-width="1.1" stroke-linejoin="round">
<g transform="rotate(-17 23 15)">
<path d="M16 4H26L31 9V27H16Z" fill="#f7f8fb"/><path d="M26 4V9H31Z" fill="#c5ccd8"/>
</g>
<g transform="rotate(15 41 15)">
<path d="M34 5H49V27H34Z" fill="#ffd666"/>
</g>
<g transform="rotate(2 31 13)">
<path d="M24 2.5H35L40 7.5V27H24Z" fill="#ffffff"/><path d="M35 2.5V7.5H40Z" fill="#c5ccd8"/>
</g>
</g>
<g stroke-linecap="round" fill="none" stroke-width="1.5">
<path d="M27.5 8H32" stroke="#2fa57c"/><path d="M27.5 12H36.5" stroke="#9aa5b5"/><path d="M27.5 15.8H36.5" stroke="#9aa5b5"/>
<path d="M18.6 10.8L24 9.2" stroke="#9aa5b5"/><path d="M42 10.6L47 12" stroke="#b98a1d"/><path d="M41 14.4L46 15.8" stroke="#b98a1d"/>
</g>
"""
TRASH_ICONS = {
    "user-trash": TRASH_HEAD + TRASH_BODY,
    "user-trash-full": TRASH_HEAD + TRASH_PAPER + TRASH_BODY,
}
TRASH_FOLDERS = ("scalable", "16", "22", "24")


def trash_icons(themes):
    """Replaces the full-colour Trash in WhiteSur's light and dark themes."""
    for theme in THEMES.values():
        for folder in TRASH_FOLDERS:
            if not (themes / theme / "places" / folder).is_dir():
                continue
            target = own_folder(themes / theme / "places" / folder)
            for name, text in TRASH_ICONS.items():
                path = target / f"{name}.svg"
                if path.is_symlink():
                    path.unlink()
                path.write_text(text, encoding="utf-8")


# The Templates folder: WhiteSur draws on it the "A" of another system's
# applications folder. Ours is a page waiting to be filled.
TEMPLATE_PAGE = ('<rect x="24" y="25.5" width="16" height="21" rx="2.5" fill="none" stroke="#14629f" '
                 'stroke-opacity=".8" stroke-width="2" stroke-dasharray="4 2.6"/>'
                 '<path d="M28.5 36h7M32 32.500v7" stroke="#14629f" stroke-opacity=".8" stroke-width="2" stroke-linecap="round"/>')
TEMPLATE_SYMBOL = """<svg xmlns="http://www.w3.org/2000/svg" width="{size}" height="{size}" viewBox="0 0 16 16">
 <defs><style id="current-color-scheme" type="text/css">.ColorScheme-Text {{ color:#363636; }}</style></defs>
 <g class="ColorScheme-Text" fill="none" stroke="currentColor" stroke-linecap="round">
  <rect x="3" y="1.500" width="10" height="13" rx="2" stroke-width="1.2" stroke-dasharray="2.600 1.700"/>
  <path d="M5.600 8h4.800M8 5.600v4.800" stroke-width="1.200"/>
 </g>
</svg>
"""


def template_folder_icons(themes):
    """Replaces every drawing of the Templates folder, in every theme,
    colour and size (links keep pointing at the replaced files)."""
    for theme in themes.glob("WhiteSur*"):
        for path in sorted((theme / "places").rglob("*.svg")):
            name = path.name
            if "templates" not in name or "folder" not in name or path.is_symlink():
                continue
            size = path.parent.name
            if "symbolic" in name or size.split("@")[0] in ("16", "22", "24"):
                path.write_text(TEMPLATE_SYMBOL.format(size=int(size.split("@")[0]) if size[:2].isdigit() else 16), encoding="utf-8")
                continue
            plain = path.with_name(name.replace("_templates", "").replace("-templates", ""))
            if not plain.exists():
                plain = path.with_name("folder.svg")
            drawing = plain.read_text(encoding="utf-8")
            end = drawing.rindex("</svg>")
            path.write_text(drawing[:end] + TEMPLATE_PAGE + drawing[end:], encoding="utf-8")


def main():
    themes = Path(sys.argv[1])
    text_file_icon(themes)
    trash_icons(themes)
    template_folder_icons(themes)
    preview_dir = Path(sys.argv[2]) if len(sys.argv) > 2 else None
    for variant, theme in THEMES.items():
        for name, (draw, colour) in ICONS.items():
            text = icon(draw(), colour)
            for folder_name in FOLDERS:
                target = own_folder(themes / theme / "apps" / folder_name)
                path = target / f"{name}.svg"
                if path.is_symlink():
                    path.unlink()
                path.write_text(text, encoding="utf-8")
            if variant == "dark":
                target = themes / PAPIRUS_DARK / "scalable" / "apps"
                target.mkdir(parents=True, exist_ok=True)
                (target / f"{name}.svg").write_text(text, encoding="utf-8")
            if variant == "light" and name.startswith("@DISTRO_ID@-"):
                target = themes / FALLBACK / "scalable" / "apps"
                target.mkdir(parents=True, exist_ok=True)
                (target / f"{name}.svg").write_text(text, encoding="utf-8")
            if preview_dir:
                preview_dir.mkdir(parents=True, exist_ok=True)
                (preview_dir / f"{name}-{variant}.svg").write_text(text, encoding="utf-8")
    if preview_dir:
        preview_dir.mkdir(parents=True, exist_ok=True)
        for name, text in TRASH_ICONS.items():
            (preview_dir / f"{name}.svg").write_text(text, encoding="utf-8")
    (themes / PAPIRUS_DARK / "index.theme").write_text(
        "[Icon Theme]\n"
        "Name=Papirus Dark (@DISTRO_NAME@)\n"
        "Comment=Papirus Dark with the icons of the @DISTRO_NAME@ apps\n"
        "Inherits=Papirus-Dark\n"
        "Hidden=true\n"
        "Directories=scalable/apps\n\n"
        "[scalable/apps]\n"
        "Size=128\nMinSize=8\nMaxSize=512\nType=Scalable\nContext=Applications\n", encoding="utf-8")


if __name__ == "__main__":
    main()
