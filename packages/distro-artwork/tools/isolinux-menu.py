#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Write the look of the live medium's BIOS boot menu (ADR-0182).

Usage: isolinux-menu.py LOGO_PNG ACCENT OUTPUT_DIR

isolinux's vesamenu draws a 640x480 picture with text in 80 columns and
30 rows of 8x16 cells on it. It has no rounded boxes or own fonts, so the
menu follows the GRUB theme (ADR-0164) as far as it can: the same
near-black background, the logo centred above the entries, the entries in
the theme's text colour, the highlighted one on the accent (ACCENT, the
default system accent from branding.env, ADR-0175), and a grey hint line.
Writes splash.png and stdmenu.cfg; the entries come from live-build's
templates in build/live-build/config/bootloaders.
"""

import sys
from pathlib import Path

from PIL import Image

WIDTH, HEIGHT = 640, 480
CELL_HEIGHT = 16
BACKGROUND = (0x0A, 0x0F, 0x0D)
LOGO = 56
# Text rows: the logo above row 10, the entries from row 12, the hints
# lower down. The menu is 40 columns wide, centred in the 80.
FIRST_ROW = 12
LOGO_TOP = (FIRST_ROW - 2) * CELL_HEIGHT - LOGO

STDMENU = """# Look of the boot menu, written by tools/isolinux-menu.py (ADR-0182).
menu resolution {width} {height}
menu background splash.png
menu color screen     * #00000000 #00000000 none
menu color border     * #00000000 #00000000 none
menu color title      * #ffe8eeec #00000000 none
menu color unsel      * #ffe8eeec #00000000 none
menu color hotkey     * #ffe8eeec #00000000 none
menu color sel        * #ffffffff #e0{accent} none
menu color hotsel     * #ffffffff #e0{accent} none
menu color disabled   * #ff6f7a76 #00000000 none
menu color scrollbar  * #00000000 #00000000 none
menu color tabmsg     * #ff6f7a76 #00000000 none
menu color cmdmark    * #ff6f7a76 #00000000 none
menu color cmdline    * #ffe8eeec #00000000 none
menu color pwdborder  * #00000000 #00000000 none
menu color pwdheader  * #ffe8eeec #00000000 none
menu color pwdentry   * #ffe8eeec #00000000 none
menu color timeout_msg * #ff6f7a76 #00000000 none
menu color timeout    * #ff6f7a76 #00000000 none
menu color help       * #ff6f7a76 #00000000 none
menu width 40
menu hshift 20
menu margin 2
menu vshift {first_row}
menu rows 4
menu timeoutrow {timeout_row}
menu tabmsgrow {tab_row}
menu cmdlinerow {tab_row}
menu helpmsgrow {help_row}
menu tabmsg Choose with the arrow keys and press Enter.
menu autoboot Starting in # second{{,s}}
"""


def hex_colour(value):
    value = value.lstrip("#")
    if len(value) != 6:
        raise SystemExit(f"not a #RRGGBB colour: {value}")
    return value.lower()


def main(argv):
    if len(argv) != 4:
        sys.stderr.write(__doc__)
        return 2
    logo_path, accent, output = argv[1], hex_colour(argv[2]), Path(argv[3])
    output.mkdir(parents=True, exist_ok=True)

    splash = Image.new("RGB", (WIDTH, HEIGHT), BACKGROUND)
    logo = Image.open(logo_path).convert("RGBA").resize((LOGO, LOGO), Image.LANCZOS)
    splash.paste(logo, ((WIDTH - LOGO) // 2, LOGO_TOP), logo)
    splash.save(output / "splash.png")

    (output / "stdmenu.cfg").write_text(STDMENU.format(
        width=WIDTH, height=HEIGHT, accent=accent, first_row=FIRST_ROW,
        timeout_row=FIRST_ROW + 6, tab_row=FIRST_ROW + 8, help_row=FIRST_ROW + 10),
        encoding="utf-8")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
