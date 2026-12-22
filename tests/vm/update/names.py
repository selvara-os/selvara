#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Prints what an application shows, through AT-SPI: one line per showing
node, "ROLE<TAB>NAME".

Runs in the guest's graphical session (XDG_RUNTIME_DIR set), with the
accessibility bus on (tests/smoke/guest.py enable).

Usage: names.py APPLICATION [SECONDS INTERVAL]
APPLICATION "*" reads every application. With SECONDS and INTERVAL the
tree is read again and again for that long (progress shown while an update
downloads) and every different line is printed once, with the time.
"""

import os
import sys
import time

import gi

gi.require_version("Atspi", "2.0")
from gi.repository import Atspi, GLib  # noqa: E402


def children(node):
    try:
        count = node.get_child_count()
    except GLib.Error:
        return []
    return [c for c in (node.get_child_at_index(i) for i in range(count)) if c is not None]


def showing(node):
    # NAMES_ALL=1 lists the nodes that are not on screen too (a page longer
    # than its window).
    if os.environ.get("NAMES_ALL") == "1":
        return True
    try:
        return node.get_state_set().contains(Atspi.StateType.SHOWING)
    except GLib.Error:
        return False


def walk(node, out, depth=0):
    if depth > 60:
        return
    for child in children(node):
        try:
            if showing(child):
                name = child.get_name()
                if name:
                    out.append("%s\t%s" % (child.get_role_name(), name.replace("\n", " ")))
        except GLib.Error:
            continue
        walk(child, out, depth + 1)


def snapshot(application):
    out = []
    desktop = Atspi.get_desktop(0)
    for app in children(desktop):
        if application == "*" or app.get_name() == application:
            walk(app, out)
    return out


def main(argv):
    if len(argv) < 2:
        sys.stderr.write(__doc__)
        return 2
    if len(argv) == 2:
        print("\n".join(snapshot(argv[1])))
        return 0
    end = time.time() + float(argv[2])
    seen = set()
    start = time.time()
    while time.time() < end:
        for line in snapshot(argv[1]):
            if line not in seen:
                seen.add(line)
                print("%6.1f\t%s" % (time.time() - start, line), flush=True)
        time.sleep(float(argv[3]))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
