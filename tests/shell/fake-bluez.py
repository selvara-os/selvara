#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""A stand-in for BlueZ on a bus of its own, for pictures and checks of the
Bluetooth symbol (ADR-0947). Nothing of the real system bus is touched.

Usage: fake-bluez.py STATE.json

STATE.json is {"adapter": true, "powered": true, "devices": {"phone":
{"Name": "Pixel 8", "Icon": "phone", "Paired": true, "Connected": true}}}.
With "adapter": false the service is on the bus with no adapter (the symbol
is hidden then). The file is read again when it changes; adapters, devices
and properties that come, go or change are told on the bus as BlueZ tells
them. The service name is org.bluez on the bus in DBUS_SYSTEM_BUS_ADDRESS.
"""
import json
import os
import re
import sys

import dbus
import dbus.mainloop.glib
import dbus.service
from gi.repository import GLib

ADAPTER = "/org/bluez/hci0"
ADAPTER_BOOL = ("Powered", "Discoverable", "Pairable", "Discovering")
DEVICE_BOOL = ("Paired", "Trusted", "Blocked", "LegacyPairing", "Connected", "ServicesResolved")


def adapter_properties(state):
    return dbus.Dictionary({
        "Address": dbus.String("00:11:22:33:44:55"), "AddressType": dbus.String("public"),
        "Name": dbus.String("test-computer"), "Alias": dbus.String("test-computer"),
        "Class": dbus.UInt32(0x10c), "Powered": dbus.Boolean(state.get("powered", True)),
        "Discoverable": dbus.Boolean(False), "DiscoverableTimeout": dbus.UInt32(180),
        "Pairable": dbus.Boolean(True), "PairableTimeout": dbus.UInt32(0), "Discovering": dbus.Boolean(False),
        "UUIDs": dbus.Array([], signature="s"), "Modalias": dbus.String("usb:v1D6Bp0246d0540"),
    }, signature="sv")


def device_properties(key, values):
    index = sum(ord(c) for c in key) % 200
    props = {"Address": f"AA:BB:CC:DD:EE:{index:02X}", "Name": key, "Class": 0x5a020c, "Icon": "phone",
             "Paired": True, "Trusted": True, "Blocked": False, "LegacyPairing": False, "Connected": False,
             "ServicesResolved": False, "RSSI": -50}
    props.update(values)
    props.setdefault("Alias", props["Name"])
    result = dbus.Dictionary(signature="sv")
    for name, value in props.items():
        if name in DEVICE_BOOL:
            result[name] = dbus.Boolean(value)
        elif name == "Class":
            result[name] = dbus.UInt32(value)
        elif name == "RSSI":
            result[name] = dbus.Int16(value)
        else:
            result[name] = dbus.String(value)
    result["Adapter"] = dbus.ObjectPath(ADAPTER)
    result["UUIDs"] = dbus.Array([], signature="s")
    result["Appearance"] = dbus.UInt16(0)
    result["Modalias"] = dbus.String("bluetooth:v004Cp0001d0000")
    return result


class Node(dbus.service.Object):
    """One object path with its interfaces."""

    def __init__(self, bus, path, interfaces):
        super().__init__(bus, path)
        self.interfaces = interfaces

    @dbus.service.method("org.freedesktop.DBus.Properties", in_signature="ss", out_signature="v")
    def Get(self, interface, name):
        return self.interfaces[interface][name]

    @dbus.service.method("org.freedesktop.DBus.Properties", in_signature="s", out_signature="a{sv}")
    def GetAll(self, interface):
        return self.interfaces.get(interface, dbus.Dictionary(signature="sv"))

    @dbus.service.method("org.freedesktop.DBus.Properties", in_signature="ssv", out_signature="")
    def Set(self, interface, name, value):
        self.interfaces[interface][name] = value
        self.PropertiesChanged(interface, {name: value}, dbus.Array([], signature="s"))

    @dbus.service.signal("org.freedesktop.DBus.Properties", signature="sa{sv}as")
    def PropertiesChanged(self, interface, changed, invalidated):
        pass


class Root(Node):
    """/, the object manager."""

    def __init__(self, bus):
        super().__init__(bus, "/", {})
        self.nodes = {}

    @dbus.service.method("org.freedesktop.DBus.ObjectManager", out_signature="a{oa{sa{sv}}}")
    def GetManagedObjects(self):
        return dbus.Dictionary({dbus.ObjectPath(path): node.interfaces for path, node in self.nodes.items()},
                               signature="oa{sa{sv}}")

    @dbus.service.signal("org.freedesktop.DBus.ObjectManager", signature="oa{sa{sv}}")
    def InterfacesAdded(self, path, interfaces):
        pass

    @dbus.service.signal("org.freedesktop.DBus.ObjectManager", signature="oas")
    def InterfacesRemoved(self, path, interfaces):
        pass


def main():
    state_file = sys.argv[1]
    # Never the real system bus: a private one, started by the caller.
    address = os.environ.get("DBUS_SYSTEM_BUS_ADDRESS", "")
    if not address.startswith("unix:") or address == "unix:path=/run/dbus/system_bus_socket":
        sys.exit("fake-bluez.py: DBUS_SYSTEM_BUS_ADDRESS must be the address of a private bus")
    dbus.mainloop.glib.DBusGMainLoop(set_as_default=True)
    bus = dbus.SystemBus()
    name = dbus.service.BusName("org.bluez", bus)
    root = Root(bus)
    empty = dbus.Dictionary(signature="sv")
    manager = Node(bus, "/org/bluez", {"org.bluez.AgentManager1": empty, "org.bluez.ProfileManager1": empty})
    root.nodes["/org/bluez"] = manager
    seen = {"mtime": 0}

    def put(path, interfaces):
        node = Node(bus, path, interfaces)
        root.nodes[path] = node
        root.InterfacesAdded(dbus.ObjectPath(path), interfaces)

    def drop(path):
        node = root.nodes.pop(path)
        root.InterfacesRemoved(dbus.ObjectPath(path), dbus.Array(list(node.interfaces), signature="s"))
        node.remove_from_connection()

    def reload():
        try:
            mtime = os.stat(state_file).st_mtime_ns
        except OSError:
            return True
        if mtime == seen["mtime"]:
            return True
        seen["mtime"] = mtime
        with open(state_file, encoding="utf-8") as stream:
            state = json.load(stream)
        wanted_devices = {f"{ADAPTER}/dev_{re.sub(r'[^A-Za-z0-9_]', '_', key)}": (key, values) for key, values in state.get("devices", {}).items()} \
            if state.get("adapter", True) else {}
        for path in [p for p in root.nodes if p.startswith(f"{ADAPTER}/dev_") and p not in wanted_devices]:
            drop(path)
        if not state.get("adapter", True):
            if ADAPTER in root.nodes:
                drop(ADAPTER)
            return True
        props = adapter_properties(state)
        if ADAPTER not in root.nodes:
            put(ADAPTER, {"org.bluez.Adapter1": props, "org.bluez.Media1": empty, "org.bluez.GattManager1": empty,
                          "org.bluez.LEAdvertisingManager1": empty, "org.bluez.NetworkServer1": empty})
        else:
            node = root.nodes[ADAPTER]
            changed = dbus.Dictionary({k: v for k, v in props.items() if node.interfaces["org.bluez.Adapter1"].get(k) != v}, signature="sv")
            if changed:
                node.interfaces["org.bluez.Adapter1"] = props
                node.PropertiesChanged("org.bluez.Adapter1", changed, dbus.Array([], signature="s"))
        for path, (key, values) in wanted_devices.items():
            fresh = device_properties(key, values)
            if path not in root.nodes:
                put(path, {"org.bluez.Device1": fresh})
            else:
                node = root.nodes[path]
                changed = dbus.Dictionary({k: v for k, v in fresh.items() if node.interfaces["org.bluez.Device1"].get(k) != v}, signature="sv")
                if changed:
                    node.interfaces["org.bluez.Device1"] = fresh
                    node.PropertiesChanged("org.bluez.Device1", changed, dbus.Array([], signature="s"))
        return True

    reload()
    GLib.timeout_add(300, reload)
    print("fake BlueZ on", os.environ.get("DBUS_SYSTEM_BUS_ADDRESS", "?"), flush=True)
    GLib.MainLoop().run()
    del name


if __name__ == "__main__":
    main()
