#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Presses a button of an application through AT-SPI, by its name.

Runs in the guest's graphical session (XDG_RUNTIME_DIR set), with the
accessibility bus on (tests/smoke/guest.py enable).

Usage: press.py APPLICATION BUTTON [SECONDS]
APPLICATION "*" looks in every application. The last showing button
named BUTTON is pressed (a dialog comes after the page that opened it);
waits up to SECONDS (default 30) for it to appear.
"""

import os
import sys
import time

import gi

gi.require_version("Atspi", "2.0")
from gi.repository import Atspi, GLib  # noqa: E402

BUTTON_ROLES = {Atspi.Role.PUSH_BUTTON, Atspi.Role.BUTTON} if hasattr(Atspi.Role, "BUTTON") else {Atspi.Role.PUSH_BUTTON}
# PRESS_RADIO=1 presses a radio button instead (Settings pages with choices).
if os.environ.get("PRESS_RADIO") == "1":
    BUTTON_ROLES = {Atspi.Role.RADIO_BUTTON}
# PRESS_ANY=1 presses any showing node of that name that has an action
# (a switch or a check box: their role differs between toolkits).
if os.environ.get("PRESS_ANY") == "1":
    BUTTON_ROLES = None


def children(node):
    try:
        count = node.get_child_count()
    except GLib.Error:
        return []
    return [node.get_child_at_index(i) for i in range(count) if node.get_child_at_index(i) is not None]


def showing(node):
    try:
        return node.get_state_set().contains(Atspi.StateType.SHOWING)
    except GLib.Error:
        return False


def buttons(node, name, depth=0):
    found = []
    if depth > 60:
        return found
    for child in children(node):
        try:
            if (BUTTON_ROLES is None or child.get_role() in BUTTON_ROLES) and child.get_name() == name and showing(child):
                found.append(child)
        except GLib.Error:
            continue
        found.extend(buttons(child, name, depth + 1))
    return found


def applications(name):
    desktop = Atspi.get_desktop(0)
    return [app for app in children(desktop) if name == "*" or app.get_name() == name]


def main(argv):
    if len(argv) < 3:
        sys.stderr.write(__doc__)
        return 2
    deadline = time.time() + (float(argv[3]) if len(argv) > 3 else 30.0)
    while time.time() < deadline:
        matches = []
        for app in applications(argv[1]):
            matches.extend(buttons(app, argv[2]))
        if matches:
            action = matches[-1].get_action_iface()
            if action is not None and action.do_action(0):
                return 0
        time.sleep(0.5)
    sys.stderr.write("no button %r in %r\n" % (argv[2], argv[1]))
    return 1


if __name__ == "__main__":
    sys.exit(main(sys.argv))
