#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Draws the icons of the @DISTRO_NAME@ system apps (ADR-0980).

Usage: app-icons.py THEMES_DIR [PREVIEW_DIR]

One family: every icon is a real, solid object made of a few flat shapes
on a 64 grid, with no tile, no outline and no gradient. All of them share
one small palette (forest greens, wood, cream, clay, honey, slate), and a
darker shade of the same colour is the only depth. They stay readable at
16 pixels. The light theme gets a deeper cream, so that paper does not
vanish on a light bar.

Only shapes, rotation and one clip are used: Qt's SVG renderer, which draws
the icons, has no filters. With PREVIEW_DIR the icons are also written there
as flat files, for checking.
"""

import re
import sys
from pathlib import Path

GREEN, GREEN_DARK, MOSS = "#2F9470", "#1E6B51", "#A6D3AE"
CREAM, CREAM_DARK, CREAM_INK = "#F6EFE2", "#E2D5BE", "#BBAA8D"
CLAY, CLAY_DARK = "#DE6E47", "#B5502F"
HONEY = "#EFBB4E"
BLUE, BLUE_DARK = "#6C97C9", "#456E9F"
SLATE, SLATE_LIGHT, STEEL = "#2B3037", "#4A525D", "#69737F"
WOOD, WOOD_DARK, BARK = "#E4B981", "#BC854D", "#7D4D2E"
# What the light theme has in place of the creams.
LIGHT = {CREAM: "#EAD9B8", CREAM_DARK: "#D2BC90", CREAM_INK: "#A08A5E"}


def icon(symbol, variant):
    if variant == "light":
        for dark, light in LIGHT.items():
            symbol = symbol.replace(dark, light)
    return ('<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64" viewBox="0 0 64 64">\n'
            f"{symbol}\n</svg>\n")


def rect(x, y, w, h, r, fill):
    return f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="{r}" fill="{fill}"/>'


def path(d, fill):
    return f'<path d="{d}" fill="{fill}"/>'


def dot(x, y, r, fill):
    return f'<circle cx="{x}" cy="{y}" r="{r}" fill="{fill}"/>'


def line(d, colour, width):
    return (f'<path d="{d}" fill="none" stroke="{colour}" stroke-width="{width}" '
            'stroke-linecap="round" stroke-linejoin="round"/>')


def files():
    """An open folder with a page in it."""
    return "".join([
        path("M6 17a5 5 0 0 1 5-5h12a5 5 0 0 1 3.600 1.500L30 17h23a5 5 0 0 1 5 5v26H6z", BLUE_DARK),
        rect(12, 20, 40, 26, 2.5, CREAM),
        path("M3.500 30.500A3 3 0 0 1 6.500 27h51a3 3 0 0 1 3 3.500L57.300 50a5 5 0 0 1-5 4H11.700a5 5 0 0 1-5-4z", BLUE),
    ])


def store():
    """A shop with its awning."""
    return "".join([
        rect(10, 24, 44, 32, 4, CREAM_DARK),
        rect(16, 37, 13, 19, 2, GREEN_DARK),
        rect(34, 37, 14, 11, 2, BLUE),
        *(path(f"M{8 + i * 12} 10h12v17a6 6 0 0 1-12 0z", CLAY if i % 2 == 0 else CREAM) for i in range(4)),
        rect(6, 8, 52, 7, 3, CLAY_DARK),
    ])


def settings():
    """Three sliders."""
    rows = ((18, 38, HONEY), (30, 22, CLAY), (42, 34, MOSS))
    return rect(6, 8, 52, 48, 10, SLATE_LIGHT) + "".join(
        rect(14, y, 36, 4, 2, SLATE) + dot(x, y + 2, 6, colour) for y, x, colour in rows)


def terminal():
    return "".join([
        rect(5, 9, 54, 46, 10, SLATE_LIGHT),
        rect(8, 12, 48, 40, 7.5, SLATE),
        line("M17 24l9 8-9 8", CREAM, 5.5),
        rect(32, 36.5, 14, 6.5, 1.5, MOSS),
    ])


def text_editor():
    """A written page and a pencil."""
    return "".join([
        rect(7, 6, 40, 52, 5, CREAM),
        *(rect(14, y, w, 3.6, 1.8, CREAM_INK) for y, w in ((17, 23), (25, 20), (33, 15), (41, 10))),
        '<g transform="translate(-4.500 1) rotate(38 46 38) translate(0 1.500)">',
        rect(41, 12, 11, 33, 0, CLAY),
        rect(41, 12, 5.5, 33, 0, CLAY_DARK),
        rect(41, 6, 11, 8, 3, STEEL),
        path("M41 45h11l-5.500 12z", WOOD),
        path("M44.700 53h3.600l-1.800 4z", SLATE),
        "</g>",
    ])


def mail():
    """An envelope closed with sealing wax."""
    return "".join([
        rect(5, 13, 54, 39, 5, CREAM),
        path("M5 18a5 5 0 0 1 5-5h44a5 5 0 0 1 5 5L35.500 36.500a5.500 5.500 0 0 1-7 0z", CREAM_DARK),
        dot(32, 36, 8.5, CLAY),
        dot(32, 36, 4.5, CLAY_DARK),
    ])


def activity_monitor():
    bars = ((14, 14, MOSS), (24, 25, MOSS), (34, 19, MOSS), (44, 31, HONEY))
    return rect(6, 8, 52, 48, 10, GREEN_DARK) + "".join(rect(x, 48 - h, 7, h, 2.5, colour) for x, h, colour in bars)


def preview():
    """A framed picture of hills."""
    return "".join([
        rect(5, 9, 54, 46, 5, CREAM),
        '<clipPath id="view"><rect x="10" y="14" width="44" height="36" rx="2"/></clipPath><g clip-path="url(#view)">',
        rect(10, 14, 44, 36, 0, BLUE),
        dot(41, 24, 6, HONEY),
        path("M6 50l16-20 14 20z", GREEN),
        path("M24 50l14-15 20 17z", GREEN_DARK),
        "</g>",
    ])


def slice_of_wood(x, y, r, fill):
    """A disc a little uneven, as a cut trunk is."""
    n = [round(r * k, 1) for k in (.62, .42, 1.04, 1.05, .58, .4, .97, .98, .6, .45, 1.02, .55)]
    d = (f"M{x - r} {y}c0-{n[0]} {n[1]}-{n[2]} {n[3]}-{r}c{n[4]} 0 {r} {n[5]} {n[6]} {n[7]}"
         f"c0 {n[8]}-{n[9]} {r}-{n[10]} {r}c-{n[11]} 0-{r}-{n[1]}-{r}-{n[7]}z")
    return path(d, fill)


def rings():
    """The rings of a tree trunk (ADR-0464)."""
    return "".join([
        slice_of_wood(32, 32, 27, BARK),
        slice_of_wood(32, 32, 22.5, WOOD),
        slice_of_wood(31, 33, 17, WOOD_DARK),
        slice_of_wood(31, 33, 14, WOOD),
        slice_of_wood(30, 34, 9, WOOD_DARK),
        slice_of_wood(30, 34, 6, WOOD),
        dot(29.5, 34.5, 2.2, BARK),
        path("M30 34L50.500 19l3 5z", BARK),
    ])


def welcome():
    """A door opening on the light."""
    return "".join([
        rect(13, 5, 38, 54, 4, GREEN_DARK),
        rect(18, 10, 28, 49, 1.5, HONEY),
        path("M18 10l19 6v43l-19 0z", GREEN),
        dot(32.5, 37, 2.3, CREAM),
    ])


def installer():
    """A parcel."""
    return "".join([
        path("M7 24l6-13a3 3 0 0 1 2.700-1.700h32.600A3 3 0 0 1 51 11l6 13z", WOOD_DARK),
        rect(7, 23, 50, 34, 4, WOOD),
        path("M27 9.300h10l2 13.700v9H25v-9z", CREAM),
        line("M32 35v13M25.500 42.500l6.500 6.500 6.500-6.500", BARK, 5),
    ])


def migration():
    """A suitcase."""
    return "".join([
        line("M24 17v-5a4 4 0 0 1 4-4h8a4 4 0 0 1 4 4v5", SLATE_LIGHT, 5),
        rect(5, 16, 54, 40, 7, CLAY),
        rect(14, 16, 7, 40, 0, CLAY_DARK),
        rect(43, 16, 7, 40, 0, CLAY_DARK),
        rect(13, 31, 9, 7, 2, HONEY),
        rect(42, 31, 9, 7, 2, HONEY),
    ])


def crash_report():
    """Two plasters."""
    strip = (rect(2, 22, 60, 20, 10, WOOD) + rect(21, 22, 22, 20, 0, CREAM)
             + "".join(dot(x, y, 1.7, WOOD_DARK) for x in (9, 15, 49, 55) for y in (28, 36)))
    return "".join(f'<g transform="rotate({angle} 32 32)">{strip}</g>' for angle in (-45, 45))


def calendar():
    return "".join([
        rect(7, 9, 50, 48, 7, CREAM),
        path("M7 16a7 7 0 0 1 7-7h36a7 7 0 0 1 7 7v7H7z", CLAY),
        rect(18, 4, 5, 11, 2.5, SLATE_LIGHT),
        rect(41, 4, 5, 11, 2.5, SLATE_LIGHT),
        *(rect(x, y, 7, 7, 2, GREEN if (x, y) == (39, 40) else CREAM_INK) for y in (30, 40) for x in (17, 28, 39)),
    ])


def calculator():
    return rect(10, 5, 44, 54, 8, SLATE_LIGHT) + rect(16, 11, 32, 12, 3, MOSS) + "".join(
        rect(x, y, 8, 7, 2.2, CLAY if x == 40 else CREAM) for y in (28, 37.5, 47) for x in (16, 28, 40))


def screenshot():
    """A camera."""
    return "".join([
        path("M21 15l3-6a3 3 0 0 1 2.700-1.700h10.600A3 3 0 0 1 40 9l3 6z", SLATE_LIGHT),
        rect(5, 14, 54, 41, 8, SLATE_LIGHT),
        rect(5, 25, 54, 18, 0, CLAY),
        dot(32, 34, 15, CREAM),
        dot(32, 34, 10.5, SLATE),
        dot(28.5, 30.5, 3, BLUE),
        dot(51, 20, 2.3, HONEY),
    ])


def keyboard():
    """A keyboard."""
    keys = [rect(x, y, 6, 6, 1.6, CREAM) for y in (22, 31) for x in (11, 20, 29, 38, 47)]
    return "".join([rect(4, 14, 56, 37, 7, SLATE_LIGHT), *keys,
                    rect(11, 40, 6, 6, 1.6, CREAM), rect(20, 40, 24, 6, 1.6, MOSS), rect(47, 40, 6, 6, 1.6, CLAY)])


def panorama():
    """Windows laid out side by side."""
    return "".join([
        rect(5, 10, 31, 25, 4, BLUE),
        rect(40, 10, 19, 25, 4, HONEY),
        rect(5, 39, 19, 15, 4, MOSS),
        rect(28, 39, 31, 15, 4, CLAY),
    ])


def windows_app():
    """A program's window with a parcel in it."""
    return "".join([
        rect(5, 9, 54, 46, 7, CREAM),
        path("M5 16a7 7 0 0 1 7-7h40a7 7 0 0 1 7 7v5H5z", BLUE_DARK),
        dot(13, 15, 2.2, CREAM),
        dot(20, 15, 2.2, CREAM),
        rect(21, 30, 22, 18, 2, WOOD),
        rect(21, 26, 22, 7, 1.5, WOOD_DARK),
        rect(29, 26, 6, 12, 0, HONEY),
    ])


# name: drawing. system-file-manager is Files (our Dolphin), the terminal
# icon is the Terminal's (kitty, Alacritty and Konsole show it too).
ICONS = {
    "@DISTRO_ID@-settings": settings,
    "@DISTRO_ID@-store": store,
    "@DISTRO_ID@-preview": preview,
    "@DISTRO_ID@-text-editor": text_editor,
    "@DISTRO_ID@-mail": mail,
    "@DISTRO_ID@-monitor": activity_monitor,
    "@DISTRO_ID@-welcome": welcome,
    "@DISTRO_ID@-installer": installer,
    "@DISTRO_ID@-crashreport": crash_report,
    "@DISTRO_ID@-rings": rings,
    "@DISTRO_ID@-migration": migration,
    "@DISTRO_ID@-calendar": calendar,
    "@DISTRO_ID@-calculator": calculator,
    "@DISTRO_ID@-panorama": panorama,
    "@DISTRO_ID@-windows-app": windows_app,
    "@DISTRO_ID@-keyboard": keyboard,
    "system-file-manager": files,
    "spectacle": screenshot,
    "org.kde.spectacle": screenshot,
    "@DISTRO_ID@-screenshot": screenshot,
    "@DISTRO_ID@-terminal": terminal,
    "Alacritty": terminal,
    "alacritty": terminal,
}
# Their packages install the hicolor version themselves: data/*.svg there is
# this script's drawing for the dark theme.
OWN_FALLBACK = {f"@DISTRO_ID@-{app}" for app in ("calendar", "calculator", "panorama", "windows-app")}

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


# WhiteSur's bright folders in the blue of ours, flat, with a cream symbol.
FOLDER_BLUES = {
    "#60c0f0": BLUE, "#60c4fb": BLUE, "#3ab8fb": BLUE,
    "#27affa": BLUE_DARK, "#009ef8": BLUE_DARK, "#14629f": CREAM,
}


def folder_colours(themes):
    """Recolours every blue folder of WhiteSur, in every theme and size
    (links keep pointing at the changed files)."""
    for theme in themes.glob("WhiteSur*"):
        for path in sorted((theme / "places").rglob("*.svg")):
            if path.is_symlink():
                continue
            text = path.read_text(encoding="utf-8")
            changed = text
            for old, new in FOLDER_BLUES.items():
                changed = changed.replace(old, new).replace(old.upper(), new)
            if changed != text:
                # The symbol was a faint shadow; now it is painted on.
                changed = re.sub(r' opacity="\.15"\s*/>', f' fill="{CREAM}" opacity=".88"/>', changed)
                # The glow under the folder is a picture in the old blue.
                changed = re.sub(r"<image\b[^>]*/>|<image\b.*?</image>", "", changed, flags=re.S)
                path.write_text(changed, encoding="utf-8")


def main():
    themes = Path(sys.argv[1])
    text_file_icon(themes)
    trash_icons(themes)
    template_folder_icons(themes)
    folder_colours(themes)
    preview_dir = Path(sys.argv[2]) if len(sys.argv) > 2 else None
    for variant, theme in THEMES.items():
        for name, draw in ICONS.items():
            text = icon(draw(), variant)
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
            if variant == "light" and name.startswith("@DISTRO_ID@-") and name not in OWN_FALLBACK:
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
