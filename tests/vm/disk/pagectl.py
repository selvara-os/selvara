#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Reads and presses the installer's controls through AT-SPI, by role and
accessible name (ADR-0421). Runs as root in the live system, next to the
installer that tests/vm/disk/disktest.py starts with the accessibility bus
on; talks to AT-SPI over D-Bus with python3-dbus only (the live image has
no Atspi typelib).

The session bus of the installer is read from /run/disktest-bus.

Usage: pagectl.py dump                  every showing node of the installer
                                        as JSON lines (role, name,
                                        description, states, extents,
                                        actions, value)
       pagectl.py find ROLE NAME        the first showing node with ROLE and
                                        NAME (both regular expressions
                                        matched against the whole role name
                                        and name), as JSON
       pagectl.py press ROLE NAME       run its first action (Press, Toggle)
       pagectl.py wait ROLE NAME SECS [enabled]
                                        wait until it shows (and is enabled)

Exits 1 when the node is not found, 2 on a usage error.
"""

import json
import re
import sys
import time

import dbus

ACCESSIBLE = "org.a11y.atspi.Accessible"
COMPONENT = "org.a11y.atspi.Component"
ACTION = "org.a11y.atspi.Action"
VALUE = "org.a11y.atspi.Value"
PROPERTIES = "org.freedesktop.DBus.Properties"
# AtspiStateType (at-spi2-core 2.56 atspi-constants.h), the ones the test reads.
STATES = {"checked": 4, "editable": 7, "enabled": 8, "focused": 12, "selected": 23,
          "sensitive": 24, "showing": 25, "visible": 30}
SHOWING = STATES["showing"]
APPLICATION = "calamares"


def connect():
    with open("/run/disktest-bus") as handle:
        address = handle.read().strip()
    session = dbus.bus.BusConnection(address)
    a11y = session.get_object("org.a11y.Bus", "/org/a11y/bus").GetAddress(dbus_interface="org.a11y.Bus")
    return dbus.bus.BusConnection(str(a11y))


def plain(text):
    """The page writes a no-break space between a number and its unit
    ("69 GB"); a user sees, and the test matches, a space."""
    return str(text).replace("\u00a0", " ").replace("\u202f", " ")


class Node:
    def __init__(self, bus, name, path):
        self.bus, self.name_, self.path = bus, str(name), str(path)
        self.obj = bus.get_object(self.name_, self.path, introspect=False)

    def prop(self, interface, name):
        return self.obj.Get(interface, name, dbus_interface=PROPERTIES)

    def name(self):
        return plain(self.prop(ACCESSIBLE, "Name"))

    def description(self):
        return plain(self.prop(ACCESSIBLE, "Description"))

    def role(self):
        return str(self.obj.GetRoleName(dbus_interface=ACCESSIBLE))

    def states(self):
        words = [int(word) for word in self.obj.GetState(dbus_interface=ACCESSIBLE)]
        bits = set()
        for index, word in enumerate(words):
            for bit in range(32):
                if word & (1 << bit):
                    bits.add(index * 32 + bit)
        return bits

    def children(self):
        try:
            return [Node(self.bus, n, p) for n, p in self.obj.GetChildren(dbus_interface=ACCESSIBLE)]
        except dbus.DBusException:
            return []

    def interfaces(self):
        try:
            return [str(i) for i in self.obj.GetInterfaces(dbus_interface=ACCESSIBLE)]
        except dbus.DBusException:
            return []

    def extents(self):
        try:
            return [int(v) for v in self.obj.GetExtents(dbus.UInt32(0), dbus_interface=COMPONENT)]
        except dbus.DBusException:
            return None

    def actions(self):
        try:
            return [str(a[0]) for a in self.obj.GetActions(dbus_interface=ACTION)]
        except dbus.DBusException:
            return []

    def value(self):
        try:
            return [float(self.prop(VALUE, key)) for key in ("CurrentValue", "MinimumValue", "MaximumValue")]
        except dbus.DBusException:
            return None

    def describe(self):
        bits = self.states()
        interfaces = self.interfaces()
        info = {"role": self.role(), "name": self.name(), "description": self.description(),
                "states": sorted(word for word, bit in STATES.items() if bit in bits),
                "extents": self.extents() if COMPONENT in interfaces else None,
                "actions": self.actions() if ACTION in interfaces else [],
                "value": self.value() if VALUE in interfaces else None}
        return info


def application(bus):
    root = Node(bus, "org.a11y.atspi.Registry", "/org/a11y/atspi/accessible/root")
    for app in root.children():
        try:
            if app.name() == APPLICATION:
                return app
        except dbus.DBusException:
            continue
    return None


def walk(node, depth=0):
    """Showing nodes, depth first, in the order of the tree."""
    if depth > 80:
        return
    for child in node.children():
        try:
            if SHOWING not in child.states():
                continue
        except dbus.DBusException:
            continue
        yield child
        yield from walk(child, depth + 1)


def find(bus, role, pattern):
    app = application(bus)
    if app is None:
        return None
    regex, roles = re.compile(pattern), re.compile(role)
    for node in walk(app):
        try:
            if roles.fullmatch(node.role()) and regex.fullmatch(node.name()):
                return node
        except dbus.DBusException:
            continue
    return None


def main(argv):
    if len(argv) < 2:
        sys.stderr.write(__doc__)
        return 2
    bus = connect()
    command = argv[1]
    if command == "dump":
        app = application(bus)
        if app is None:
            return 1
        for node in walk(app):
            try:
                print(json.dumps(node.describe(), ensure_ascii=False))
            except dbus.DBusException:
                continue
        return 0
    if command in ("find", "press") and len(argv) == 4:
        node = find(bus, argv[2], argv[3])
        if node is None:
            return 1
        if command == "press":
            node.obj.DoAction(dbus.Int32(0), dbus_interface=ACTION)
        print(json.dumps(node.describe(), ensure_ascii=False))
        return 0
    if command == "wait" and len(argv) in (5, 6):
        deadline = time.time() + float(argv[4])
        while time.time() < deadline:
            node = find(bus, argv[2], argv[3])
            if node is not None:
                info = node.describe()
                if len(argv) == 5 or "enabled" in info["states"]:
                    print(json.dumps(info, ensure_ascii=False))
                    return 0
            time.sleep(1)
        return 1
    sys.stderr.write(__doc__)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv))
