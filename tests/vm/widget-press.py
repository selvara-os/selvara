#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Presses a menu row (or any showing node with an action) of the desktop
shell through AT-SPI, by its name, the way a screen reader user would
(tests/vm/test-widgets.sh).

Runs in the guest's graphical session (XDG_RUNTIME_DIR set), with the
accessibility bus on.

Usage: widget-press.py NAME [SECONDS]   press the first showing node named NAME that has an action
       widget-press.py --dump           print ROLE<TAB>NAME<TAB>ACTIONS of every showing node of the shell
       widget-press.py --rects          print ROLE<TAB>NAME<TAB>X<TAB>Y<TAB>WIDTH<TAB>HEIGHT in screen
                                        pixels of every showing node of the shell (the widget cards)
"""

import sys
import time

import gi

gi.require_version("Atspi", "2.0")
from gi.repository import Atspi, GLib  # noqa: E402

ROLES = {
    "menu item",
    "push button",
    "button",
    "toggle button",
    "check box",
    "check menu item",
    "radio button",
    "radio menu item",
    "list item",
}


def nodes(node, depth=0):
    if depth > 40 or node is None:
        return
    try:
        count = node.get_child_count()
    except GLib.Error:
        return
    for i in range(count):
        child = node.get_child_at_index(i)
        if child is None:
            continue
        yield child
        yield from nodes(child, depth + 1)


def app_matches(app):
    name = (app.get_name() or "").lower()
    return "shell" in name or "selvara" in name


def walk_shell():
    desktop = Atspi.get_desktop(0)
    for i in range(desktop.get_child_count()):
        app = desktop.get_child_at_index(i)
        if app is None or not app_matches(app):
            continue
        yield from nodes(app)


def main():
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    wanted = sys.argv[1]
    seconds = float(sys.argv[2]) if len(sys.argv) > 2 else 15
    deadline = time.time() + seconds
    while True:
        for node in walk_shell():
            try:
                name = node.get_name() or ""
                role = node.get_role_name()
                if not node.get_state_set().contains(Atspi.StateType.SHOWING):
                    continue
                if wanted == "--dump":
                    action = node.get_action_iface()
                    n = action.get_n_actions() if action is not None else 0
                    if name:
                        print(f"{role}\t{name}\t{n}")
                    continue
                if wanted == "--rects":
                    try:
                        rect = node.get_extents(Atspi.CoordType.SCREEN)
                        if name and rect.width > 0 and rect.height > 0:
                            print(f"{role}\t{name}\t{rect.x}\t{rect.y}\t{rect.width}\t{rect.height}")
                    except GLib.Error:
                        pass
                    continue
                if name != wanted or role not in ROLES:
                    continue
                action = node.get_action_iface()
                if action is None or action.get_n_actions() == 0:
                    continue
                action.do_action(0)
                print(f"pressed {role} {name}")
                return 0
            except GLib.Error:
                continue
        if wanted in ("--dump", "--rects"):
            return 0
        if time.time() > deadline:
            print(f"no showing row named {wanted!r} with an action", file=sys.stderr)
            return 1
        time.sleep(1)


if __name__ == "__main__":
    sys.exit(main())
