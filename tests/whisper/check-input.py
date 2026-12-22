#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Checks what `shots.sh keys` or `shots.sh wheel` printed (ADR-0477).

Usage: shots.sh keys | check-input.py keys
       shots.sh wheel | check-input.py wheel

keys: Right and Left move the volume slider by five percent; Down leaves the
slider for the next row (Mute), Return on Mute runs it (and the menu stays
open: the focus stays), Down goes to the row after (Output), not to the
first one, and Up twice comes back to the slider.
wheel: a mouse wheel's notches arrive as angles, a touchpad's swipes as
pixels, and a touchpad that gives only angles counts as a wheel.
"""

import sys

EXPECTED = {
    "keys": [
        "start: focus=slider(62) lastVolume=-1 muteRuns=0",
        "after two Right: focus=slider(72) lastVolume=72 muteRuns=0",
        "after Left: focus=slider(67) lastVolume=67 muteRuns=0",
        "after Down: focus=Mute lastVolume=67 muteRuns=0",
        "after Return on the next row: focus=Mute lastVolume=67 muteRuns=1",
        "after Down again: focus=Output lastVolume=67 muteRuns=1",
        "after Up twice: focus=slider(67) lastVolume=67 muteRuns=1",
    ],
    "wheel": ["wheel events: wheel 120; wheel -120; touchpad 15; touchpad -9; wheel 60"],
}


def main():
    kind = sys.argv[1] if len(sys.argv) > 1 else ""
    if kind not in EXPECTED:
        sys.exit("usage: check-input.py keys|wheel")
    lines = [line.strip() for line in sys.stdin.read().splitlines()]
    failed = 0
    for want in EXPECTED[kind]:
        if want in lines:
            print("ok   " + want)
        else:
            print("FAIL " + want)
            failed += 1
    sys.exit(1 if failed else 0)


main()
