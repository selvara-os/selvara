#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Presses a button of a running app through the accessibility tree, the way
# a screen reader user would (tests/vm/test-b0-updater.sh).
# Usage: atspi-press.py APP NAME      press the first showing button named NAME
#        atspi-press.py APP --dump    print role and name of every node
import sys

import gi

gi.require_version("Atspi", "2.0")
from gi.repository import Atspi  # noqa: E402

app_name, wanted = sys.argv[1], sys.argv[2]
desktop = Atspi.get_desktop(0)


def walk(node, depth=0):
    if depth > 40 or node is None:
        return
    for i in range(node.get_child_count()):
        child = node.get_child_at_index(i)
        if child is None:
            continue
        yield child
        yield from walk(child, depth + 1)


for i in range(desktop.get_child_count()):
    app = desktop.get_child_at_index(i)
    if app is None or app.get_name() != app_name:
        continue
    for node in walk(app):
        name = node.get_name() or ""
        role = node.get_role_name()
        if wanted == "--dump":
            if name:
                print(f"{role}\t{name}")
            continue
        showing = node.get_state_set().contains(Atspi.StateType.SHOWING)
        if name == wanted and showing and role in ("push button", "button", "toggle button"):
            action = node.get_action_iface()
            if action is not None and action.get_n_actions() > 0:
                action.do_action(0)
                print(f"pressed {name}")
                sys.exit(0)
if wanted != "--dump":
    print(f"no showing button named {wanted!r} in {app_name}", file=sys.stderr)
    sys.exit(1)
