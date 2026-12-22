#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Checks the logs that shots.sh writes: every page of ours puts its column
at the same place and the same width (ADR-0449), and at the same inset
whether it scrolls or not.

Usage: check-layout.py LOG [LOG...]

A line of the log looks like
  wallpaper: grab-windows: ITEM settingsColumn 296,76 680x2400
Pages that scroll or not, short or long, must agree on x and width.
"""
import re
import sys

failed = False
for path in sys.argv[1:]:
    seen = {}
    for line in open(path, encoding="utf-8"):
        m = re.match(r"(\w+): grab-windows: ITEM settingsColumn (\d+),\d+ (\d+)x\d+", line)
        if m:
            seen[m.group(1)] = (int(m.group(2)), int(m.group(3)))
    places = set(seen.values())
    if len(seen) < 2:
        print(f"FAIL {path}: fewer than two pages reported a column")
        failed = True
    elif len(places) != 1:
        print(f"FAIL {path}: the pages disagree on the column (x, width): {sorted(seen.items())}")
        failed = True
    else:
        print(f"ok   {path}: {len(seen)} pages, column at x={places.copy().pop()[0]}, width {places.copy().pop()[1]}")
sys.exit(1 if failed else 0)
