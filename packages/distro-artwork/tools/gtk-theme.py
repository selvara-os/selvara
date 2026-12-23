#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Generate the GTK themes of @DISTRO_NAME@: one light and one dark theme for
every accent offered in Settings > Appearance.

Usage: gtk-theme.py NAME DEFAULT_ACCENT OUTPUT_DIR

The default accent gives the themes NAME and NAME-dark; every other accent
gives NAME-<accent> and NAME-<accent>-dark. For each theme:

  OUTPUT_DIR/themes/<theme>/gtk-3.0/gtk.css
      GTK's own Adwaita (built into libgtk-3, so nothing is copied) in its
      light or dark form, then the colours of the accent: links, the accent
      and selection colour pairs, text selection. Applications that draw
      with GTK colours, Firefox among them, read these.
  OUTPUT_DIR/themes/<theme>/colors-gtk4.css
      The same colours for GTK 4 and libadwaita, which use their built-in
      theme; the GTK settings service copies this block into the user's
      gtk-4.0/gtk.css.
  OUTPUT_DIR/flatpak.links
      Source and destination pairs for dh_link: each theme as an unmanaged
      Flatpak theme extension.

Named themes, because a running GTK 3 application re-reads the theme name
from GSettings and so takes a change of light, dark or accent at once.
gtk-application-prefer-dark-theme is read only when the application starts
(Nightly 3, item 27), and so is the user's gtk.css, which therefore holds no
colours for GTK 3.

The Flatpak links matter for readability. A sandbox does not see
/usr/share/themes. GTK then falls back to light Adwaita, and Firefox, on a
dark desktop, switches to a theme named Adwaita; for those names it takes its
link and accent colours from the desktop portal's accent-color, which on KDE
is the palette's selection colour: a dark tint, unreadable as text on dark
grey. No theme name here may start with "adw" (docs/decisions.md).

In the dark theme the accent is used in a light shade, in the light theme in
a dark shade: the first shade, going from the accent towards white or black,
that reaches CONTRAST on every ground below.
"""

import colorsys
import sys
from pathlib import Path

# The accents of Tokens.qml, in its order; "" is the default accent.
ACCENTS = (
    ("", None),
    ("blue", "#6C97C9"),
    ("purple", "#9A83C4"),
    ("pink", "#C77B9B"),
    ("red", "#D2604A"),
    ("orange", "#DE8A47"),
    ("yellow", "#E0B04A"),
    ("graphite", "#9A8F7C"),
)

CONTRAST = 4.6
VISITED = "#9B59C9"
FLATPAK_ARCHES = ("x86_64", "aarch64")

# What accent-coloured text is drawn on: the views, windows and raised
# surfaces of GTK's Adwaita and of our applications, and the row under the
# pointer in Firefox's address bar list (the text colour at 17% over the
# view).
VARIANTS = {
    "": {
        "adwaita": "resource:///org/gtk/libgtk/theme/Adwaita/gtk-contained.css",
        "grounds": ("#FFFFFF", "#FAF6ED", "#F5F1E8", "#EAE4D6", "#D8D0BF"),
        "towards": -1,
        "on_accent": "#FFFFFF",
        "secondary": "#5C5442",
    },
    "-dark": {
        "adwaita": "resource:///org/gtk/libgtk/theme/Adwaita/gtk-contained-dark.css",
        "grounds": ("#201E19", "#2A2721", "#35312A", "#36322B", "#3F3A32", "#5C5649"),
        "towards": 1,
        "on_accent": "#201E19",
        "secondary": "#B8AE9B",
    },
}

# Adwaita's own selectors (GTK 3.24), repeated so that these later rules of
# equal weight win.
LINKS = ("button:link > label, button:visited > label, button:link, button:visited, *:link,\n"
         "button:link > label:hover, button:visited > label:hover, button:hover:link, button:hover:visited, *:link:hover,\n"
         "button:link > label:active, button:visited > label:active, button:active:link, button:active:visited, *:link:active,\n"
         "button:link > label:backdrop, button:visited > label:backdrop, button:backdrop:link, button:backdrop:visited, *:link:backdrop")
VISITED_LINKS = ("button:link > label:visited, button:visited > label:visited, button:visited, *:link:visited,\n"
                 "button:visited > label:hover, button:hover:visited, *:link:visited:hover,\n"
                 "button:visited > label:backdrop, button:backdrop:visited, *:link:visited:backdrop")
SELECTED_LINKS = ("*:selected button:link > label, *:selected button:visited > label, *:selected button:link,\n"
                  "*:selected button:visited, *:selected *:link, *:selected *:link:visited, *:selected *:link:hover,\n"
                  "*:selected *:link:active")
TEXT_SELECTION = ("selection, label selection, entry selection, textview text selection,\n"
                  ".view text selection:focus, .view text selection, textview text selection:focus,\n"
                  ".view text:selected:focus, .view text:selected, textview text:selected:focus, textview text:selected")


def rgb(colour):
    return tuple(int(colour[i:i + 2], 16) / 255 for i in (1, 3, 5))


def luminance(colour):
    linear = [c / 12.92 if c <= 0.03928 else ((c + 0.055) / 1.055) ** 2.4 for c in rgb(colour)]
    return 0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2]


def ratio(a, b):
    high, low = sorted((luminance(a), luminance(b)), reverse=True)
    return (high + 0.05) / (low + 0.05)


def shade(colour, variant):
    """colour, made lighter (dark theme) or darker (light theme) in steps of
    its HLS lightness until it reaches CONTRAST on every ground."""
    hue, lightness, saturation = colorsys.rgb_to_hls(*rgb(colour))
    grounds = VARIANTS[variant]["grounds"]
    while True:
        result = "#" + "".join(f"{round(c * 255):02X}" for c in colorsys.hls_to_rgb(hue, lightness, saturation))
        if all(ratio(result, ground) >= CONTRAST for ground in grounds):
            return result
        if not 0.0 < lightness < 1.0:
            raise ValueError(f"no shade of {colour} reaches {CONTRAST}:1")
        lightness = min(1.0, max(0.0, lightness + 0.005 * VARIANTS[variant]["towards"]))


def stylesheet(base, variant):
    """The colours and rules of one accent in one theme."""
    values = VARIANTS[variant]
    accent = shade(base, variant)
    visited = shade(VISITED, variant)
    on_accent = values["on_accent"]
    secondary = values["secondary"]
    defines = (
        ("selvara_accent_base", base),
        ("link_color", accent),
        ("link_visited_color", visited),
        ("visited_link_color", visited),
        # libadwaita's names; Firefox reads the _bg_ pair as AccentColor.
        ("accent_color", accent),
        ("accent_bg_color", accent),
        ("accent_fg_color", on_accent),
        # Firefox reads this pair as SelectedItem and SelectedItemText.
        ("theme_selected_bg_color", accent),
        ("theme_selected_fg_color", on_accent),
        ("selvara_text_secondary", secondary),
    )
    lines = [f"@define-color {name} {value};" for name, value in defines]
    lines += [
        "",
        f"{LINKS} {{ color: {accent}; }}",
        f"{VISITED_LINKS} {{ color: {visited}; }}",
        f"{SELECTED_LINKS} {{ color: {on_accent}; }}",
        # Firefox reads this as Highlight and HighlightText.
        f"{TEXT_SELECTION} {{ background-color: {accent}; color: {on_accent}; }}",
        f".dim-label, label.dim-label, .subtitle, .caption {{ color: {secondary}; opacity: 1; }}",
    ]
    return "\n".join(lines) + "\n"


def main():
    name, default_accent, out = sys.argv[1], sys.argv[2], Path(sys.argv[3])
    links = []
    for slug, base in ACCENTS:
        for variant, values in VARIANTS.items():
            theme = name + (f"-{slug}" if slug else "") + variant
            colours = stylesheet((base or default_accent).upper(), variant)
            folder = out / "themes" / theme
            (folder / "gtk-3.0").mkdir(parents=True, exist_ok=True)
            (folder / "gtk-3.0" / "gtk.css").write_text(
                f'@import url("{values["adwaita"]}");\n\n{colours}', encoding="utf-8")
            (folder / "colors-gtk4.css").write_text(colours, encoding="utf-8")
            for arch in FLATPAK_ARCHES:
                links.append(f"usr/share/themes/{theme}/gtk-3.0 "
                             f"var/lib/flatpak/extension/org.gtk.Gtk3theme.{theme}/{arch}/3.22")
    (out / "flatpak.links").write_text("\n".join(links) + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()
