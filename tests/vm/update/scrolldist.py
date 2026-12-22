#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""How far a page moved for NOTCHES wheel notches, from two extents.py
listings taken before and after.

Usage: scrolldist.py BEFORE AFTER NOTCHES
Prints "per_notch=<pixels> moved=<nodes that moved> common=<nodes in both>".
Only nodes that moved vertically are used, and the answer is the median of
their movement (the fixed parts of the window do not count). Exit status 1
when nothing moved.
"""

import statistics
import sys


def load(path):
    nodes = {}
    for line in open(path, encoding="utf-8").read().splitlines():
        parts = line.split("\t")
        if len(parts) != 6:
            continue
        role, name, x, y, w, h = parts
        nodes.setdefault((role, name, x), []).append(int(y))
    return nodes


def main(argv):
    before, after, notches = load(argv[1]), load(argv[2]), int(argv[3])
    deltas, common = [], 0
    for key, ys in before.items():
        if key in after and len(after[key]) == len(ys):
            common += 1
            for a, b in zip(ys, after[key]):
                if a != b:
                    deltas.append(abs(b - a))
    if not deltas:
        print("per_notch=0 moved=0 common=%d" % common)
        return 1
    print("per_notch=%.1f moved=%d common=%d" % (statistics.median(deltas) / notches, len(deltas), common))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
