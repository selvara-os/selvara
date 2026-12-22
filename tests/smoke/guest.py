#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Guest side of the smoke test: inspects the shell through AT-SPI.

Runs inside the dev VM in the user's session (XDG_RUNTIME_DIR set,
SMOKE_SHELL_APP the shell's application name). Every
shell surface and control is reached through its accessible name, so the
test also checks that the accessibility labels exist.

Usage: guest.py COMMAND [ARGS]
  enable                    turn on the accessibility bus and wait for the shell
  showing PATH...           succeed when every PATH is on screen
  hidden PATH...            succeed when no PATH is on screen
  press PATH                run the accessible Press action of PATH
  count PATH MIN            succeed when PATH has at least MIN children
  buttons PATH              list the showing buttons below PATH with their
                            window extents (name, x, y, width, height)
  contains PATH TEXT [SECONDS]
                            succeed when a descendant of PATH has TEXT in its name
  app NAME [SECONDS]        wait until an application named NAME is registered
  describe PATH             print the accessible description of PATH
  active PATH [SECONDS]     succeed when the window of PATH has the keyboard
  text APP NAME [SECONDS]   print the text of the first element named NAME
                            in the application APP (any application)

PATH is a list of accessible names joined by '/', e.g. "Top Bar/Control
Center". The first element names a top-level surface of the shell; each
next one matches the first descendant with that name at any depth below the
previous one. An element "#N" selects the previous node's child at index N
(negative counts from the end), for controls with changing names.
"""

import os
import subprocess
import sys
import time

import gi

gi.require_version("Atspi", "2.0")
from gi.repository import Atspi  # noqa: E402

# The shell binary name (<id>-shell), passed by smoke.sh from branding.env.
SHELL = os.environ["SMOKE_SHELL_APP"]
TIMEOUT = 10.0
POLL = 0.25


def applications():
    desktop = Atspi.get_desktop(0)
    for index in range(desktop.get_child_count()):
        app = desktop.get_child_at_index(index)
        if app is not None:
            yield app


def find_application(name):
    for app in applications():
        try:
            if app.get_name() == name:
                return app
        except gi.repository.GLib.Error:
            continue
    return None


def children(node):
    for index in range(node.get_child_count()):
        child = node.get_child_at_index(index)
        if child is not None:
            yield child


def find_descendant(node, name, depth=0):
    if depth > 12:
        return None
    for child in children(node):
        if child.get_name() == name:
            return child
        found = find_descendant(child, name, depth + 1)
        if found is not None:
            return found
    return None


def resolve(path):
    node = find_application(SHELL)
    if node is None:
        return None
    elements = path.split("/")
    # A surface the shell creates anew (the notification popups) can leave
    # its old window in the tree for a while: prefer the one on screen.
    windows = [c for c in children(node) if c.get_name() == elements[0]]
    node = next((w for w in windows if is_showing(w)), windows[-1] if windows else None)
    for name in elements[1:]:
        if node is None:
            return None
        if name.startswith("#"):
            items = list(children(node))
            index = int(name[1:])
            node = items[index] if -len(items) <= index < len(items) else None
        else:
            node = find_descendant(node, name)
    return node


def is_showing(node):
    return node is not None and node.get_state_set().contains(Atspi.StateType.SHOWING)


def wait_until(predicate, timeout=TIMEOUT):
    deadline = time.monotonic() + timeout
    while True:
        if predicate():
            return True
        if time.monotonic() >= deadline:
            return False
        time.sleep(POLL)


def names_below(node, depth=0):
    if depth > 12:
        return
    for child in children(node):
        yield child.get_name() or ""
        yield from names_below(child, depth + 1)


def cmd_enable():
    subprocess.run(
        ["busctl", "--user", "set-property", "org.a11y.Bus", "/org/a11y/bus",
         "org.a11y.Status", "IsEnabled", "b", "true"],
        check=True,
    )
    return wait_until(lambda: find_application(SHELL) is not None, 20)


def cmd_showing(*paths):
    return wait_until(lambda: all(is_showing(resolve(p)) for p in paths))


def cmd_hidden(*paths):
    return wait_until(lambda: not any(is_showing(resolve(p)) for p in paths))


def cmd_press(path):
    node = resolve(path)
    if node is None:
        print(f"not found: {path}", file=sys.stderr)
        return False
    action = node.get_action_iface()
    if action is None or action.get_n_actions() == 0:
        print(f"no accessible action: {path}", file=sys.stderr)
        return False
    # The Press action wherever it is in the list (a menu item lists
    # SetFocus first); the first action otherwise.
    names = [Atspi.Action.get_action_name(node, i).lower() for i in range(action.get_n_actions())]
    index = names.index("press") if "press" in names else 0
    return action.do_action(index)


def cmd_count(path, minimum):
    minimum = int(minimum)

    def enough():
        node = resolve(path)
        return node is not None and node.get_child_count() >= minimum

    ok = wait_until(enough)
    node = resolve(path)
    print(f"{path}: {node.get_child_count() if node else 'not found'} children")
    return ok


def cmd_buttons(path):
    """Prints, one per line, the name and window extents (x y width height)
    of every showing button below PATH, as tab-separated values."""
    node = resolve(path)
    if node is None:
        print(f"not found: {path}", file=sys.stderr)
        return False

    def walk(item, depth=0):
        if depth > 14:
            return
        for child in children(item):
            if child.get_role() == Atspi.Role.PUSH_BUTTON and is_showing(child):
                extents = child.get_extents(Atspi.CoordType.WINDOW)
                print(f"{child.get_name()}\t{extents.x}\t{extents.y}\t{extents.width}\t{extents.height}")
            walk(child, depth + 1)

    walk(node)
    return True


def cmd_extents(path):
    """Prints the name and logical extents (x y width height, in window
    coordinates) of the node at PATH, tab-separated."""
    node = resolve(path)
    if node is None:
        print(f"not found: {path}", file=sys.stderr)
        return False
    extents = node.get_extents(Atspi.CoordType.WINDOW)
    print(f"{path}\t{extents.x}\t{extents.y}\t{extents.width}\t{extents.height}")
    return True


# Roles a screen-reader user can operate, which therefore need a name.
INTERACTIVE = {
    Atspi.Role.PUSH_BUTTON, Atspi.Role.TOGGLE_BUTTON, Atspi.Role.CHECK_BOX,
    Atspi.Role.RADIO_BUTTON, Atspi.Role.SLIDER, Atspi.Role.COMBO_BOX,
    Atspi.Role.SPIN_BUTTON, Atspi.Role.ENTRY, Atspi.Role.PASSWORD_TEXT,
    Atspi.Role.MENU_ITEM, Atspi.Role.CHECK_MENU_ITEM, Atspi.Role.LIST_ITEM,
    Atspi.Role.PAGE_TAB, Atspi.Role.LINK,
}


def cmd_unnamed(application=None):
    """Prints every showing control of an application (the shell by
    default) that a screen reader could reach without a name, as
    window > parent > role, one per line. Fails when there is one."""
    name = application or SHELL
    app = find_application(name)
    if app is None:
        print(f"not found: {name}", file=sys.stderr)
        return False
    found = []

    def walk(item, trail, depth=0):
        if depth > 25:
            return
        for child in children(item):
            if not is_showing(child):
                continue
            role = child.get_role()
            name = (child.get_name() or "").strip()
            if role in INTERACTIVE and not name:
                found.append(" > ".join(trail + [child.get_role_name()]))
            walk(child, trail + ([name] if name else []), depth + 1)

    for window in children(app):
        if is_showing(window):
            walk(window, [window.get_name() or "(window)"])
    for line in found:
        print(line)
    return not found


def cmd_contains(path, text, seconds=None):
    def present():
        node = resolve(path)
        return node is not None and any(text in name for name in names_below(node))

    return wait_until(present, float(seconds) if seconds else TIMEOUT)


def cmd_app(name, seconds="30"):
    return wait_until(lambda: find_application(name) is not None, float(seconds))


def cmd_describe(path):
    node = resolve(path)
    if node is None:
        return False
    print(node.get_description() or "")
    return True


def cmd_active(path, seconds=None):
    def active():
        node = resolve(path.split("/")[0])
        return node is not None and node.get_state_set().contains(Atspi.StateType.ACTIVE)

    return wait_until(active, float(seconds) if seconds else TIMEOUT)


def cmd_text(application, name, seconds="30"):
    found = []

    def present():
        app = find_application(application)
        node = find_descendant(app, name) if app is not None else None
        if node is None:
            return False
        if node.get_text_iface() is None:
            return False
        found.append(Atspi.Text.get_text(node, 0, Atspi.Text.get_character_count(node)))
        return bool(found[-1])

    if not wait_until(present, float(seconds)):
        return False
    print(found[-1])
    return True


COMMANDS = {
    "enable": cmd_enable,
    "showing": cmd_showing,
    "hidden": cmd_hidden,
    "press": cmd_press,
    "count": cmd_count,
    "buttons": cmd_buttons,
    "extents": cmd_extents,
    "unnamed": cmd_unnamed,
    "contains": cmd_contains,
    "app": cmd_app,
    "describe": cmd_describe,
    "active": cmd_active,
    "text": cmd_text,
}


def main(argv):
    if len(argv) < 2 or argv[1] not in COMMANDS:
        sys.stderr.write(__doc__)
        return 2
    return 0 if COMMANDS[argv[1]](*argv[2:]) else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv))
