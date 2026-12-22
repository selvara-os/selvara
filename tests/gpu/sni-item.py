#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""A status icon for testing the shell's tray host (ADR-0355).

Usage: sni-item.py [--id ID] [--status Active|Passive|NeedsAttention] [--pixmap]

Registers an org.kde.StatusNotifierItem with kded's watcher, with a
DBusMenu of three entries (a plain one, a checkbox, a submenu), and prints
every call it receives (Activate, ContextMenu, GetLayout, Event...), so a
test can see what the host did.
"""

import argparse
import os
import sys

import dbus
import dbus.service
from dbus.mainloop.glib import DBusGMainLoop
from gi.repository import GLib

ITEM = "org.kde.StatusNotifierItem"
MENU = "com.canonical.dbusmenu"


def log(*words):
    print(*words, flush=True)


class Item(dbus.service.Object):
    def __init__(self, bus, args):
        super().__init__(bus, "/StatusNotifierItem")
        self.args = args

    def props(self):
        pixmaps = dbus.Array([], signature="(iiay)")
        if self.args.pixmap:
            size = 22
            # One colour: drawn as a symbol in the bar's colour.
            data = bytes([255, 40, 40, 40]) * size * size
            pixmaps = dbus.Array([dbus.Struct((size, size, dbus.ByteArray(data)), signature=None)], signature="(iiay)")
        return {
            "Category": "ApplicationStatus",
            "Id": self.args.id,
            "Title": "Test item",
            "Status": self.args.status,
            "IconName": "" if self.args.pixmap else "applications-games",
            "IconPixmap": pixmaps,
            "AttentionIconName": "",
            "ToolTip": dbus.Struct(("", dbus.Array([], signature="(iiay)"), "Test tooltip", ""), signature="sa(iiay)ss"),
            "ItemIsMenu": False,
            "Menu": dbus.ObjectPath("/MenuBar"),
        }

    @dbus.service.method("org.freedesktop.DBus.Properties", in_signature="ss", out_signature="v")
    def Get(self, interface, name):
        log("Get", name)
        return self.props()[name]

    @dbus.service.method("org.freedesktop.DBus.Properties", in_signature="s", out_signature="a{sv}")
    def GetAll(self, interface):
        log("GetAll", interface)
        return self.props()

    @dbus.service.method(ITEM, in_signature="ii")
    def Activate(self, x, y):
        log("Activate", x, y)

    @dbus.service.method(ITEM, in_signature="ii")
    def SecondaryActivate(self, x, y):
        log("SecondaryActivate", x, y)

    @dbus.service.method(ITEM, in_signature="ii")
    def ContextMenu(self, x, y):
        log("ContextMenu", x, y)

    @dbus.service.method(ITEM, in_signature="is")
    def Scroll(self, delta, orientation):
        log("Scroll", delta, orientation)

    @dbus.service.signal(ITEM, signature="s")
    def NewStatus(self, status):
        pass


def node(identifier, props, children=()):
    return dbus.Struct((dbus.Int32(identifier), dbus.Dictionary(props, signature="sv"),
                        dbus.Array([dbus.Struct(c, signature=None) for c in children], signature="v")), signature=None)


class Menu(dbus.service.Object):
    def __init__(self, bus):
        super().__init__(bus, "/MenuBar")

    @dbus.service.method(MENU, in_signature="iias", out_signature="u(ia{sv}av)")
    def GetLayout(self, parent, depth, names):
        log("GetLayout", parent, depth)
        sub = node(4, {"label": "Sub_menu", "children-display": "submenu"}, [node(5, {"label": "Inner entry"})])
        root = node(0, {"children-display": "submenu"}, [
            node(1, {"label": "_Open Test"}),
            node(2, {"label": "Mute", "toggle-type": "checkmark", "toggle-state": 1}),
            node(3, {"type": "separator"}),
            sub,
        ])
        return dbus.UInt32(1), root

    @dbus.service.method(MENU, in_signature="isvu")
    def Event(self, identifier, event, data, timestamp):
        log("Event", identifier, event)

    @dbus.service.method(MENU, in_signature="i", out_signature="b")
    def AboutToShow(self, identifier):
        log("AboutToShow", identifier)
        return False


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--id", default="test-item")
    parser.add_argument("--status", default="Active")
    parser.add_argument("--pixmap", action="store_true")
    args = parser.parse_args()
    DBusGMainLoop(set_as_default=True)
    bus = dbus.SessionBus()
    name = dbus.service.BusName(f"org.kde.StatusNotifierItem-{os.getpid()}-1", bus)
    item = Item(bus, args)
    menu = Menu(bus)
    watcher = bus.get_object("org.kde.StatusNotifierWatcher", "/StatusNotifierWatcher")
    watcher.RegisterStatusNotifierItem(name.get_name(), dbus_interface="org.kde.StatusNotifierWatcher")
    hosts = watcher.Get("org.kde.StatusNotifierWatcher", "IsStatusNotifierHostRegistered", dbus_interface="org.freedesktop.DBus.Properties")
    log("registered", name.get_name(), "host registered:", bool(hosts))
    GLib.MainLoop().run()


if __name__ == "__main__":
    sys.exit(main())
