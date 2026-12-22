#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""A stand-in for UPower on a bus of its own, for pictures and checks of the
batteries of devices (ADR-0937). Nothing of the real system bus is touched.

Usage: fake-upower.py STATE.json

STATE.json is {"devices": {"name": {"Type": 5, "Model": "...", "Percentage": 6,
"State": 2, ...}}}; the file is read again when it changes, and devices that
come, go or change are told on the bus as UPower tells them. The service name
is org.freedesktop.UPower on the bus in DBUS_SYSTEM_BUS_ADDRESS.
"""
import json
import os
import sys

import dbus
import dbus.mainloop.glib
import dbus.service
from gi.repository import GLib

BASE = "/org/freedesktop/UPower/devices/"
TYPES = {"Type": "u", "State": "u", "BatteryLevel": "u", "WarningLevel": "u", "Percentage": "d",
         "PowerSupply": "b", "IsPresent": "b", "IsRechargeable": "b"}


def typed(properties):
    out = {"NativePath": "", "Vendor": "", "Model": "", "Serial": "", "Type": 0, "PowerSupply": False, "IsPresent": True,
           "State": 2, "Percentage": 0.0, "BatteryLevel": 1, "WarningLevel": 1}
    out.update(properties)
    result = dbus.Dictionary(signature="sv")
    for key, value in out.items():
        kind = TYPES.get(key)
        if kind == "u":
            result[key] = dbus.UInt32(value)
        elif kind == "d":
            result[key] = dbus.Double(value)
        elif kind == "b":
            result[key] = dbus.Boolean(value)
        else:
            result[key] = dbus.String(value)
    return result


class Device(dbus.service.Object):
    def __init__(self, bus, path, properties):
        super().__init__(bus, path)
        self.properties = typed(properties)

    @dbus.service.method("org.freedesktop.DBus.Properties", in_signature="s", out_signature="a{sv}")
    def GetAll(self, interface):
        return self.properties if interface == "org.freedesktop.UPower.Device" else dbus.Dictionary(signature="sv")

    @dbus.service.signal("org.freedesktop.DBus.Properties", signature="sa{sv}as")
    def PropertiesChanged(self, interface, changed, invalidated):
        pass


class UPower(dbus.service.Object):
    def __init__(self, bus):
        super().__init__(bus, "/org/freedesktop/UPower")
        self.devices = {}

    @dbus.service.method("org.freedesktop.UPower", out_signature="ao")
    def EnumerateDevices(self):
        return [dbus.ObjectPath(path) for path in self.devices]

    @dbus.service.signal("org.freedesktop.UPower", signature="o")
    def DeviceAdded(self, path):
        pass

    @dbus.service.signal("org.freedesktop.UPower", signature="o")
    def DeviceRemoved(self, path):
        pass


def main():
    state_file = sys.argv[1]
    dbus.mainloop.glib.DBusGMainLoop(set_as_default=True)
    bus = dbus.SystemBus()
    name = dbus.service.BusName("org.freedesktop.UPower", bus)
    upower = UPower(bus)
    seen = {"mtime": 0}

    def reload():
        try:
            mtime = os.stat(state_file).st_mtime_ns
        except OSError:
            return True
        if mtime == seen["mtime"]:
            return True
        seen["mtime"] = mtime
        with open(state_file, encoding="utf-8") as stream:
            wanted = {BASE + key: value for key, value in json.load(stream)["devices"].items()}
        for path in list(upower.devices):
            if path not in wanted:
                device = upower.devices.pop(path)
                upower.DeviceRemoved(dbus.ObjectPath(path))
                device.remove_from_connection()
        for path, properties in wanted.items():
            if path not in upower.devices:
                upower.devices[path] = Device(bus, path, properties)
                upower.DeviceAdded(dbus.ObjectPath(path))
            else:
                device = upower.devices[path]
                fresh = typed(properties)
                changed = dbus.Dictionary({k: v for k, v in fresh.items() if device.properties.get(k) != v}, signature="sv")
                if changed:
                    device.properties = fresh
                    device.PropertiesChanged("org.freedesktop.UPower.Device", changed, dbus.Array([], signature="s"))
        return True

    reload()
    GLib.timeout_add(300, reload)
    print("fake UPower on", os.environ.get("DBUS_SYSTEM_BUS_ADDRESS", "?"), flush=True)
    GLib.MainLoop().run()
    del name


if __name__ == "__main__":
    main()
