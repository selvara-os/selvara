#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Checks what shots.sh found about the Text Editor and Preview (visual
review of 15 Nov, items 50, 51, 52, 55).

Usage: check-apps.py [SHOTS_DIR [THEME LANG]]

Reads SHOTS_DIR/log-apps-THEME-LANG.txt (default out/beta1/shots/apps/,
dark, en) and prints one line per check; the exit status is 1 if any fails.
Checks of an app whose scenarios are not in the log are skipped.

Text Editor: one tab for the file asked for, with no empty "Untitled" next
to it, whether a leftover blank draft is there or not, and a draft with
text kept; a status line in plain words (no INSERT, Soft Tabs, a spelling
dictionary, UTF-8, "Normal"); no line numbers for plain text, line numbers
for code.
Every app: the window's title is what it shows, with no display name for Qt to
add to it. Store: no raw error text, "Selected apps" in sentence case, the
details of a problem behind "Show details". Welcome: "Lagging? Turn off
animations".
Preview: the free space above and below the picture is the same to the
pixel at every window size; its menus are in the window.
"""
import re
import sys
from pathlib import Path

root = Path(__file__).resolve().parents[2]
shots = Path(sys.argv[1]) if len(sys.argv) > 1 else root / "out/beta1/shots/apps"
theme = sys.argv[2] if len(sys.argv) > 2 else "dark"
lang = sys.argv[3] if len(sys.argv) > 3 else "en"
log = shots / f"log-apps-{theme}-{lang}.txt"
if not log.exists():
    sys.exit(f"no log {log}: run tests/apps/shots.sh {theme} {lang} first")

lines = {}
for raw in log.read_text(encoding="utf-8").splitlines():
    match = re.match(r"([\w-]+): grab-windows: (.*)", raw)
    if match:
        lines.setdefault(match.group(1), []).append(match.group(2))

failures = []


def check(ok, text):
    print(("ok   " if ok else "FAIL ") + text)
    if not ok:
        failures.append(text)


def tabs(scenario):
    for line in lines.get(scenario, []):
        match = re.match(r"TABS (\d+) ?(.*)", line)
        if match:
            return int(match.group(1)), match.group(2).split("|") if match.group(2) else []
    return None, []


def labels(scenario):
    return [line[len("LABEL "):] for line in lines.get(scenario, []) if line.startswith("LABEL ")]


def border_width(scenario):
    widths = [int(m.group(1)) for line in lines.get(scenario, [])
              if (m := re.match(r"WIDGET KateIconBorder visible \S+ (\d+)x\d+", line))]
    return max(widths) if widths else None


def item(scenario, name):
    for line in lines.get(scenario, []):
        match = re.match(r"ITEM %s (-?\d+),(-?\d+) (\d+)x(\d+)" % re.escape(name), line)
        if match:
            return tuple(int(v) for v in match.groups())
    return None


def texts(scenario):
    return [line[len("TEXT "):] for line in lines.get(scenario, []) if line.startswith("TEXT ")]


def window(scenario):
    for line in lines.get(scenario, []):
        match = re.match(r'WINDOW title="(.*)" display-name="(.*)"', line)
        if match:
            return match.groups()
    return None


JARGON = ("INSERT", "Soft Tabs", "en_US", "UTF-8", "Normal", "Zoom:")

for scenario, title in (("plain", "notes.txt"), ("bands-1100x760", "picture.png"), ("store", "Store")):
    found = window(scenario)
    if found:
        check(found[1] == "" and found[0] == title,
              f"{scenario}: window title {found[0]!r} with no display name to add ({found[1]!r})")

if "store" in lines:
    shown = texts("store")
    check(not any(("Error updating" in t or "No such ref" in t or "appstream" in t) for t in shown), "Store: no raw error text")
    check(not any(t == "Selected Apps" for t in shown), "Store: 'Selected apps', not 'Selected Apps'")
    check(any("could not be updated" in t for t in shown) <= any(t == "Show details" for t in shown), "Store: a problem's details are behind 'Show details'")
if "welcome" in lines and lang == "en":
    check("Lagging? Turn off animations" in texts("welcome"), f"Welcome: 'Lagging? Turn off animations' ({[t for t in texts('welcome') if 'agging' in t]})")

if "plain" in lines:
    count, names = tabs("plain")
    check(count == 1 and len(names) == 1 and names[0].endswith("notes.txt"), f"Text Editor opens the file in one tab (tabs: {names})")
    shown = labels("plain")
    check(not any(j in text for text in shown for j in JARGON), f"status line without jargon ({shown})")
    check(any(re.search(r"\b1\b.*\b1\b", text) for text in shown), "status line says where the cursor is")
    width = border_width("plain")
    check(width is not None and width <= 8, f"no line numbers or blank strip for plain text (margin {width} px)")
if "blank-draft" in lines:
    count, names = tabs("blank-draft")
    check(count == 1 and not any(n.startswith(("Untitled", "Senza", "Sans", "Ohne", "Sin ", "Naamloos")) for n in names),
          f"a blank leftover draft does not open next to the file (tabs: {names})")
if "kept-draft" in lines:
    count, names = tabs("kept-draft")
    check(count == 2, f"a draft with text is kept next to the file (tabs: {names})")
if "code" in lines:
    width = border_width("code")
    check(width is not None and width >= 30, f"line numbers for code (margin {width} px)")
    shown = labels("code")
    check(any("Python" in text for text in shown), f"the status line names the language ({shown})")
if "no-file" in lines:
    count, names = tabs("no-file")
    check(count == 1, f"started with no file, one empty tab (tabs: {names})")

for scenario in sorted(s for s in lines if s.startswith("bands-")):
    view = item(scenario, "viewArea")
    picture = item(scenario, "picture")
    if view and picture:
        top = picture[1] - view[1]
        bottom = (view[1] + view[3]) - (picture[1] + picture[3])
        check(top == bottom, f"{scenario}: space above the picture {top} px, below {bottom} px")
if "window" in lines:
    check(item("window", "windowMenuBar") is not None, "the menus are in the window")

sys.exit(1 if failures else 0)
