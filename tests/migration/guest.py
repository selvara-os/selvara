#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Drives the Migration Assistant through AT-SPI, inside the test VM.

Runs in the user's session (XDG_RUNTIME_DIR and DBUS_SESSION_BUS_ADDRESS set).
Every control is reached by its accessible name, so this also checks that
the names exist.

Usage: guest.py COMMAND [ARGS]
  enable              turn on the accessibility bus and wait for the app
  press NAME          press (or toggle) the showing control called NAME
  state NAME          print "checked" or "unchecked" for the check box NAME
  wait TEXT [SEC]     succeed when a showing element's name contains TEXT
  gone TEXT [SEC]     succeed when no showing element's name contains TEXT
  texts               print the name of every showing element, one per line
  choose NAME ITEM    pick ITEM in the combo box NAME
  row PREFIX          tick or untick the tree row whose name starts with PREFIX
  focus NAME          give the keyboard focus to the control NAME
  enabled NAME        print enabled or disabled; succeed only when enabled
  index PREFIX        print the position of the showing row that starts with PREFIX
  untick-others       untick every ticked box that is not a row of the file tree (browser data, Wi-Fi, apps)
  where PREFIX        print "X Y WIDTH HEIGHT" of the showing control that starts with PREFIX, in screen pixels
"""

import subprocess
import sys
import time

import gi

gi.require_version("Atspi", "2.0")
from gi.repository import Atspi  # noqa: E402

APP = "selvara-migration"


def children(node):
    for index in range(node.get_child_count()):
        child = node.get_child_at_index(index)
        if child is not None:
            yield child


def application():
    desktop = Atspi.get_desktop(0)
    for app in children(desktop):
        if app.get_name() == APP:
            return app
    return None


def showing(node):
    return node.get_state_set().contains(Atspi.StateType.SHOWING)


def walk(node, depth=0):
    if depth > 40:
        return
    for child in children(node):
        yield child
        yield from walk(child, depth + 1)


def visible_nodes():
    app = application()
    if app is None:
        return []
    return [n for n in walk(app) if showing(n)]


def all_nodes():
    app = application()
    return [] if app is None else list(walk(app))


def find(name):
    """A showing control called NAME, or one that is scrolled out of view."""
    matches = [n for n in all_nodes() if (n.get_name() or "") == name]
    for node in matches:
        if showing(node):
            return node
    return matches[0] if matches else None


def wait_for(predicate, seconds):
    deadline = time.monotonic() + seconds
    while time.monotonic() < deadline:
        if predicate():
            return True
        time.sleep(0.3)
    return predicate()


def cmd_enable():
    subprocess.run(["busctl", "--user", "set-property", "org.a11y.Bus", "/org/a11y/bus", "org.a11y.Status", "IsEnabled", "b", "true"], check=True)
    return wait_for(lambda: application() is not None, 30)


def cmd_press(name):
    if not wait_for(lambda: find(name) is not None, 20):
        print(f"not found: {name}", file=sys.stderr)
        return False
    action = find(name).get_action_iface()
    if action is None or action.get_n_actions() == 0:
        print(f"no action: {name}", file=sys.stderr)
        return False
    names = [action.get_action_name(i) for i in range(action.get_n_actions())]
    # A radio button also offers Toggle or SetFocus: ask for the press itself.
    for wanted in ("Press", "press", "Click", "click"):
        if wanted in names:
            return action.do_action(names.index(wanted))
    print(f"actions of {name}: {names}", file=sys.stderr)
    return action.do_action(0)


def cmd_state(name):
    node = find(name) or find_prefix(name)
    if node is None:
        print(f"not found: {name}", file=sys.stderr)
        return False
    print("checked" if node.get_state_set().contains(Atspi.StateType.CHECKED) else "unchecked")
    return True


def cmd_wait(text, seconds="30"):
    return wait_for(lambda: any(text in (n.get_name() or "") for n in visible_nodes()), float(seconds))


def cmd_gone(text, seconds="30"):
    return wait_for(lambda: not any(text in (n.get_name() or "") for n in visible_nodes()), float(seconds))


def cmd_texts():
    for node in visible_nodes():
        name = (node.get_name() or "").strip()
        if name:
            print(f"{node.get_role_name()}\t{name}")
    return True


def cmd_choose(name, item):
    node = find(name)
    if node is None:
        return False
    node.get_action_iface().do_action(0)
    time.sleep(0.5)
    for option in visible_nodes():
        if (option.get_name() or "") == item and option.get_role() in (Atspi.Role.MENU_ITEM, Atspi.Role.LIST_ITEM):
            return option.get_action_iface().do_action(0)
    return False


def find_prefix(prefix):
    matches = [n for n in all_nodes() if (n.get_name() or "").startswith(prefix)]
    for node in matches:
        if showing(node):
            return node
    return matches[0] if matches else None


def do_named(node, names):
    action = node.get_action_iface()
    if action is None:
        return False
    for index in range(action.get_n_actions()):
        if action.get_action_name(index) in names:
            return action.do_action(index)
    print("actions: " + ", ".join(action.get_action_name(i) for i in range(action.get_n_actions())), file=sys.stderr)
    return False


def cmd_row(prefix):
    if not wait_for(lambda: find_prefix(prefix) is not None, 30):
        print(f"not found: {prefix}", file=sys.stderr)
        return False
    return do_named(find_prefix(prefix), ("Toggle", "toggle", "Check", "Uncheck"))


def cmd_focus(name):
    node = find(name)
    if node is None:
        print(f"not found: {name}", file=sys.stderr)
        return False
    component = node.get_component_iface()
    return component is not None and component.grab_focus()


def cmd_enabled(name):
    node = find(name)
    if node is None:
        print(f"not found: {name}", file=sys.stderr)
        return False
    print("enabled" if node.get_state_set().contains(Atspi.StateType.ENABLED) else "disabled")
    return node.get_state_set().contains(Atspi.StateType.ENABLED)


def cmd_index(prefix):
    rows = [n for n in visible_nodes() if (n.get_name() or "").startswith(prefix) or ", folder," in (n.get_name() or "") or ", file," in (n.get_name() or "")]
    names = [n.get_name() for n in rows]
    for position, name in enumerate(names):
        if name.startswith(prefix):
            print(position)
            return True
    return False


def cmd_where(prefix):
    node = find_prefix(prefix)
    if node is None or not showing(node):
        print(f"not found: {prefix}", file=sys.stderr)
        return False
    box = node.get_component_iface().get_extents(Atspi.CoordType.SCREEN)
    print(box.x, box.y, box.width, box.height)
    return True


def cmd_untick_others():
    done = 0
    for node in all_nodes():
        name = node.get_name() or ""
        # The rows of the file tree are called "NAME, folder, SIZE" (or the same in another language).
        if node.get_role() != Atspi.Role.CHECK_BOX or ", " in name:
            continue
        if not node.get_state_set().contains(Atspi.StateType.CHECKED):
            continue
        if do_named(node, ("Toggle", "toggle", "Press", "press", "Click", "click")):
            done += 1
    print(f"unticked {done}")
    return True


COMMANDS = {"untick-others": cmd_untick_others, "where": cmd_where, "row": cmd_row, "focus": cmd_focus, "index": cmd_index, "enable": cmd_enable, "press": cmd_press, "state": cmd_state, "enabled": cmd_enabled, "wait": cmd_wait, "gone": cmd_gone, "texts": cmd_texts, "choose": cmd_choose}

if __name__ == "__main__":
    if len(sys.argv) < 2 or sys.argv[1] not in COMMANDS:
        print(__doc__)
        sys.exit(2)
    sys.exit(0 if COMMANDS[sys.argv[1]](*sys.argv[2:]) else 1)
