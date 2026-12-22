#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""The scenario of bluetooth-capsule-shots.sh: Bluetooth in the taskbar's
status capsule in the states a computer can be in, in the private session
of that script. Input and pictures are those of app-volume-driver.py, run
once per step.

Usage: bluetooth-capsule-driver.py OUT NAME

Environment: POSITION (the edge of the taskbar), BLUEZ_STATE (the file the
stand-in for BlueZ reads), BASE_DRIVER (app-volume-driver.py).

Pictures, as OUT/NAME-*.png (full screen):
  none        no Bluetooth adapter: the item is not there
  on          Bluetooth on, a device paired and not connected
  on-hover    the same, the pointer on the item (its tooltip and hover circle)
  connected   one device connected (the dot)
  connected-hover, two-hover   the tooltips with one and with two devices
  panel       the click on the item: the Bluetooth panel
  center      the click on the network symbol beside it: the Control Center
              with its Bluetooth tile (the tile is never pressed)
The item's place is found by comparing "none" and "on": the symbol of the
capsule's end that the item pushes out. Where it was found is written to
OUT/NAME-locate.txt.

Bluetooth turned off (the radio blocked) is not part of this scenario: it
is the kernel's rfkill, which is not private to the session.
"""
import json
import os
import subprocess
import sys
import time

OUT, NAME = sys.argv[1], sys.argv[2]
EDGE = os.environ.get("POSITION", "bottom")
STATE = os.environ["BLUEZ_STATE"]
BASE = os.environ["BASE_DRIVER"]
WIDTH, HEIGHT = 1366, 768
BAND = 100  # the bar's depth with its margin, on the screen's edge

DEVICES = {
    "paired": {"Pixel 8": {"Name": "Pixel 8", "Icon": "phone", "Paired": True, "Connected": False}},
    "one": {"Pixel 8": {"Name": "Pixel 8", "Icon": "phone", "Paired": True, "Connected": True}},
    "two": {"Pixel 8": {"Name": "Pixel 8", "Icon": "phone", "Paired": True, "Connected": True},
            "Headset": {"Name": "Headset", "Icon": "audio-headset", "Paired": True, "Connected": True}},
}
PRESETS = {
    "none": {"adapter": False},
    "on": {"adapter": True, "powered": True, "devices": DEVICES["paired"]},
    "connected": {"adapter": True, "powered": True, "devices": DEVICES["one"]},
    "two": {"adapter": True, "powered": True, "devices": DEVICES["two"]},
}


def base(steps):
    subprocess.run([sys.executable, "-I", BASE, OUT, NAME, json.dumps(steps)], check=True)


def state(name):
    with open(STATE + ".new", "w", encoding="utf-8") as stream:
        json.dump(PRESETS[name], stream)
    os.replace(STATE + ".new", STATE)
    # The stand-in reads the file every 0.3 s; the shell then redraws.
    time.sleep(3.0)


def picture(name):
    return os.path.join(OUT, f"{NAME}-{name}.png")


def changed_edge(first, second):
    """The far end, along the bar, of what differs between two pictures in the
    bar's band: for a bar along the bottom or the top the right-most column,
    for a column on the left or the right the lowest row. The capsule ends
    the bar's status group, so what lies beyond the item stays where it was,
    and the item's own symbol is the last thing that differs."""
    region = {"bottom": (WIDTH, BAND, 0, HEIGHT - BAND), "top": (WIDTH, BAND, 0, 0),
              "left": (BAND, HEIGHT, 0, 0), "right": (BAND, HEIGHT, WIDTH - BAND, 0)}[EDGE]
    width, height, x, y = region
    found = subprocess.run(
        ["magick", first, second, "-compose", "Difference", "-composite", "-crop", f"{width}x{height}+{x}+{y}", "+repage",
         "-fuzz", "10%", "-format", "%@", "info:"],
        capture_output=True, text=True, check=True).stdout.strip()
    size, _, rest = found.partition("+")
    w, h = (int(v) for v in size.split("x"))
    if w * h <= 1:
        raise SystemExit("the item did not change anything on the bar: not found")
    left, top = (int(v) for v in rest.split("+"))
    return left + x, top + y, w, h


def locate():
    box = changed_edge(picture("none"), picture("on"))
    left, top, w, h = box
    # The rune's far edge is about 4 px beyond the middle of the item's
    # 16 px slot along a horizontal bar and 6 px along a column (the rune is
    # 11 px wide and 17 px high at this size). The status group ends the bar
    # (the right end, the bottom end of a column), so the network symbol
    # lies before the item, 26 px away.
    if EDGE in ("bottom", "top"):
        centre = (left + w - 4, top + h // 2)
        neighbour = (centre[0] - 26, centre[1])
    else:
        centre = (left + w // 2, top + h - 6)
        neighbour = (centre[0], centre[1] - 26)
    with open(os.path.join(OUT, f"{NAME}-locate.txt"), "w", encoding="utf-8") as log:
        log.write(f"edge {EDGE}; difference box {box}; item {centre}; network symbol {neighbour}\n")
    return centre, neighbour


state("none")
base([["grab", "none"]])
state("on")
base([["grab", "on"]])
(item, network) = locate()
base([["move", *item], ["sleep", 1.5], ["grab", "on-hover"], ["move", 10, 10]])
state("connected")
base([["move", *item], ["sleep", 1.5], ["grab", "connected-hover"], ["move", 10, 10], ["sleep", 1.0], ["grab", "connected"]])
state("two")
base([["move", *item], ["sleep", 1.5], ["grab", "two-hover"], ["move", 10, 10]])
# The click on the item opens the Bluetooth panel; Escape closes it.
base([["click", *item], ["sleep", 1.5], ["grab", "panel"], ["key", 1], ["sleep", 1.0]])
# The network symbol beside it belongs to the capsule: the Control Center.
base([["click", *network], ["sleep", 1.8], ["grab", "center"], ["key", 1], ["sleep", 1.0]])
print("bluetooth capsule scenario done:", NAME)
