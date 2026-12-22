#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Prints the screen extents of what an application shows, through AT-SPI:
one line per showing node with a name, "ROLE<TAB>NAME<TAB>X<TAB>Y<TAB>W<TAB>H".

Runs in the guest's graphical session, accessibility bus on.

Usage: extents.py APPLICATION
APPLICATION is the AT-SPI application name, or a part of it ("*" for all).
The wheel test reads it before and after the notches (scrolldist.py).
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
            if child.get_state_set().contains(Atspi.StateType.SHOWING) and child.get_name():
                box = child.get_component_iface().get_extents(Atspi.CoordType.SCREEN)
                out.append("%s\t%s\t%d\t%d\t%d\t%d" % (child.get_role_name(), child.get_name().replace("\t", " ").replace("\n", " "), box.x, box.y, box.width, box.height))
        except (GLib.Error, AttributeError):
            pass
        walk(child, out, depth + 1)


def main(argv):
    if len(argv) != 2:
        sys.stderr.write(__doc__)
        return 2
    out = []
    for app in children(Atspi.get_desktop(0)):
        name = app.get_name() or ""
        if argv[1] == "*" or argv[1].lower() in name.lower():
            walk(app, out)
    print("\n".join(out))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
