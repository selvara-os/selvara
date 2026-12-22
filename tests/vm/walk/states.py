#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Prints the names of the showing nodes that are checked (a selected radio
button, a switch that is on), through AT-SPI, one per line.

Runs in the guest's graphical session, accessibility bus on.
Usage: states.py APPLICATION   ("*" for every application)
"""

import sys

import gi

gi.require_version("Atspi", "2.0")
from gi.repository import Atspi, GLib  # noqa: E402


def children(node):
    try:
        count = node.get_child_count()
    except GLib.Error:
        return []
    return [c for c in (node.get_child_at_index(i) for i in range(count)) if c is not None]


def walk(node, out, depth=0):
    if depth > 60:
        return
    for child in children(node):
        try:
            states = child.get_state_set()
            if states.contains(Atspi.StateType.SHOWING) and states.contains(Atspi.StateType.CHECKED) and child.get_name():
                out.append(child.get_name().replace("\n", " "))
        except GLib.Error:
            pass
        walk(child, out, depth + 1)


def main(argv):
    if len(argv) != 2:
        sys.stderr.write(__doc__)
        return 2
    out = []
    for app in children(Atspi.get_desktop(0)):
        if argv[1] == "*" or argv[1].lower() in (app.get_name() or "").lower():
            walk(app, out)
    print("\n".join(out))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
