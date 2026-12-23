#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Write the GRUB theme of @DISTRO_NAME@ (ADR-0144, restyled in ADR-0164).

Usage: grub-theme.py LOGO_PNG ACCENT OUTPUT_DIR

ACCENT is the default system accent from branding.env (#RRGGBB, ADR-0175):
the boot menu comes before any user setting.

The installed system shows the menu for 3 seconds (ADR-0921), the live
medium for 5 (ADR-0182), with the countdown under the hint. It is a near-black screen, the logo small in the centre, rounded entries
560 px wide with a highlight in the accent, and a hint line, as in the reference
design (docs/research/boot-to-login.md). Writes theme.txt, logo.png and the
pixmaps of the normal and highlighted entries (rounded boxes drawn as the
west, centre and east parts GRUB stretches). The fonts (.pf2) are made by
debian/rules with grub-mkfont: Interface Medium 16 and Interface Regular 13.
"""

import shutil
import sys
from pathlib import Path

from PIL import Image, ImageDraw

ITEM_HEIGHT = 44
ITEM_SPACING = 6
RADIUS = 10
SCALE = 4
LOGO = 56
GAP = 28
MENU_WIDTH = 560
# Room for the default entry, the snapshots (V7), recovery and firmware.
MENU_ROWS = 6
HINT = 16
COLUMN = LOGO + GAP + MENU_ROWS * (ITEM_HEIGHT + ITEM_SPACING) + GAP + HINT

THEME = f"""# GRUB theme of @DISTRO_NAME@ (ADR-0164), written by tools/grub-theme.py.
title-text: ""
desktop-color: "#0A0F0D"
terminal-font: "Interface Regular 13"
terminal-left: "0"
terminal-top: "0"
terminal-width: "100%"
terminal-height: "100%"
terminal-border: "0"

+ image {{
    left = 50%-{LOGO // 2}
    top = 50%-{COLUMN // 2}
    width = {LOGO}
    height = {LOGO}
    file = "logo.png"
}}

+ boot_menu {{
    left = 50%-{MENU_WIDTH // 2}
    top = 50%-{COLUMN // 2 - LOGO - GAP}
    width = {MENU_WIDTH}
    height = {MENU_ROWS * (ITEM_HEIGHT + ITEM_SPACING)}
    item_font = "Interface Medium 16"
    item_color = "#E8EEEC"
    selected_item_font = "Interface Medium 16"
    selected_item_color = "#FFFFFF"
    item_height = {ITEM_HEIGHT}
    item_padding = 18
    item_spacing = {ITEM_SPACING}
    item_icon_space = 0
    icon_width = 0
    icon_height = 0
    item_pixmap_style = "item_*.png"
    selected_item_pixmap_style = "select_*.png"
    scrollbar = false
}}

+ label {{
    text = "<HINT>"
    left = 0
    top = 50%+{COLUMN // 2 - HINT}
    width = 100%
    align = "center"
    font = "Interface Regular 13"
    color = "#6F7A76"
}}

+ label {{
    id = "__timeout__"
    text = "<COUNTDOWN>"
    left = 0
    top = 50%+{COLUMN // 2 + HINT // 2}
    width = 100%
    align = "center"
    font = "Interface Regular 13"
    color = "#6F7A76"
}}
"""


def box(output, prefix, fill, border):
    """A rounded entry box in three parts: west, centre and east."""
    size = ITEM_HEIGHT * SCALE
    full = Image.new("RGBA", (size * 2, size), (0, 0, 0, 0))
    ImageDraw.Draw(full).rounded_rectangle((0, 0, size * 2 - 1, size - 1), radius=RADIUS * SCALE,
                                           fill=fill, outline=border, width=SCALE)
    full = full.resize((ITEM_HEIGHT * 2, ITEM_HEIGHT), Image.LANCZOS)
    full.crop((0, 0, RADIUS, ITEM_HEIGHT)).save(output / f"{prefix}_w.png")
    full.crop((RADIUS, 0, RADIUS + 4, ITEM_HEIGHT)).save(output / f"{prefix}_c.png")
    full.crop((ITEM_HEIGHT * 2 - RADIUS, 0, ITEM_HEIGHT * 2, ITEM_HEIGHT)).save(output / f"{prefix}_e.png")


def hex_colour(value):
    value = value.lstrip("#")
    if len(value) != 6:
        raise SystemExit(f"not a #RRGGBB colour: {value}")
    return tuple(int(value[i:i + 2], 16) for i in (0, 2, 4))


# The hint under the menu and the countdown (GRUB fills in %d), in the six
# languages of the system.
HINTS = {
    "en": ("Choose with the arrow keys and press Enter.", "Starting in %d s"),
    "it": ("Scegli con le frecce e premi Invio.", "Avvio tra %d s"),
    "fr": ("Choisissez avec les flèches et appuyez sur Entrée.", "Démarrage dans %d s"),
    "de": ("Mit den Pfeiltasten wählen und Eingabe drücken.", "Start in %d s"),
    "es": ("Elige con las flechas y pulsa Intro.", "Inicio en %d s"),
    "nl": ("Kies met de pijltjestoetsen en druk op Enter.", "Start over %d s"),
}


def main(argv):
    if len(argv) != 4:
        sys.stderr.write(__doc__)
        return 2
    logo, accent, output = argv[1], hex_colour(argv[2]), Path(argv[3])
    output.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(logo, output / "logo.png")
    # Normal entries: white at 4 % with a white border at 8 %; the
    # highlighted one: the accent at 22 % with an accent border.
    box(output, "item", (255, 255, 255, 10), (255, 255, 255, 20))
    box(output, "select", accent + (56,), accent + (255,))
    # theme.txt in English, theme-<language>.txt for the others; the
    # installed system picks the one of its language (grub/l10n of
    # @DISTRO_ID@-base, ADR-0321).
    for language, (hint, countdown) in HINTS.items():
        name = "theme.txt" if language == "en" else f"theme-{language}.txt"
        text = THEME.replace("<HINT>", hint).replace("<COUNTDOWN>", countdown)
        (output / name).write_text(text, encoding="utf-8")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
