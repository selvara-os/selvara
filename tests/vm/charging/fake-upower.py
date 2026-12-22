#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""A stand-in for UPower on the system bus, for the charging indicator test.

It exports one battery and one mains adapter. The state is read from the file
named by the first argument, "STATE PERCENT AC" on one line (STATE is the
UPower number: 1 charging, 2 discharging, 4 fully charged; AC is 1 or 0), and
every change is announced with PropertiesChanged, as the real daemon does.
Run as root with the real upower service stopped.
"""
import sys

import gi

gi.require_version("Gio", "2.0")
from gi.repository import Gio, GLib  # noqa: E402

BUS = "org.freedesktop.UPower"
DEVICE_XML = """
<node><interface name='org.freedesktop.UPower.Device'>
  <method name='Refresh'/>
  <property name='NativePath' type='s' access='read'/>
  <property name='Vendor' type='s' access='read'/>
  <property name='Model' type='s' access='read'/>
  <property name='Serial' type='s' access='read'/>
  <property name='UpdateTime' type='t' access='read'/>
  <property name='Type' type='u' access='read'/>
  <property name='PowerSupply' type='b' access='read'/>
  <property name='HasHistory' type='b' access='read'/>
  <property name='HasStatistics' type='b' access='read'/>
  <property name='Online' type='b' access='read'/>
  <property name='Energy' type='d' access='read'/>
  <property name='EnergyEmpty' type='d' access='read'/>
  <property name='EnergyFull' type='d' access='read'/>
  <property name='EnergyFullDesign' type='d' access='read'/>
  <property name='EnergyRate' type='d' access='read'/>
  <property name='Voltage' type='d' access='read'/>
  <property name='ChargeCycles' type='i' access='read'/>
  <property name='TimeToEmpty' type='x' access='read'/>
  <property name='TimeToFull' type='x' access='read'/>
  <property name='Percentage' type='d' access='read'/>
  <property name='Temperature' type='d' access='read'/>
  <property name='IsPresent' type='b' access='read'/>
  <property name='State' type='u' access='read'/>
  <property name='IsRechargeable' type='b' access='read'/>
  <property name='Capacity' type='d' access='read'/>
  <property name='Technology' type='u' access='read'/>
  <property name='WarningLevel' type='u' access='read'/>
  <property name='BatteryLevel' type='u' access='read'/>
  <property name='IconName' type='s' access='read'/>
</interface></node>"""
MANAGER_XML = """
<node><interface name='org.freedesktop.UPower'>
  <method name='EnumerateDevices'><arg type='ao' direction='out'/></method>
  <method name='GetDisplayDevice'><arg type='o' direction='out'/></method>
  <method name='GetCriticalAction'><arg type='s' direction='out'/></method>
  <signal name='DeviceAdded'><arg type='o'/></signal>
  <signal name='DeviceRemoved'><arg type='o'/></signal>
  <property name='DaemonVersion' type='s' access='read'/>
  <property name='OnBattery' type='b' access='read'/>
  <property name='LidIsClosed' type='b' access='read'/>
  <property name='LidIsPresent' type='b' access='read'/>
</interface></node>"""

PATHS = {
    "ac": "/org/freedesktop/UPower/devices/line_power_AC",
    "bat": "/org/freedesktop/UPower/devices/battery_BAT0",
}

state = {"state": 2, "percent": 64.0, "ac": 0}


def battery_props():
    full = 50.0
    full_now = state["state"] == 4
    return {
        "NativePath": GLib.Variant("s", "BAT0"),
        "Vendor": GLib.Variant("s", "Test"),
        "Model": GLib.Variant("s", "Test battery"),
        "Serial": GLib.Variant("s", "1"),
        "UpdateTime": GLib.Variant("t", GLib.get_real_time() // 1000000),
        "Type": GLib.Variant("u", 2),
        "PowerSupply": GLib.Variant("b", True),
        "HasHistory": GLib.Variant("b", False),
        "HasStatistics": GLib.Variant("b", False),
        "Online": GLib.Variant("b", False),
        "Energy": GLib.Variant("d", full * state["percent"] / 100),
        "EnergyEmpty": GLib.Variant("d", 0.0),
        "EnergyFull": GLib.Variant("d", full),
        "EnergyFullDesign": GLib.Variant("d", full),
        "EnergyRate": GLib.Variant("d", 0.0 if full_now else 10.0),
        "Voltage": GLib.Variant("d", 12.0),
        "ChargeCycles": GLib.Variant("i", 10),
        "TimeToEmpty": GLib.Variant("x", 0 if state["state"] != 2 else 18000),
        "TimeToFull": GLib.Variant("x", 3600 if state["state"] == 1 else 0),
        "Percentage": GLib.Variant("d", state["percent"]),
        "Temperature": GLib.Variant("d", 30.0),
        "IsPresent": GLib.Variant("b", True),
        "State": GLib.Variant("u", state["state"]),
        "IsRechargeable": GLib.Variant("b", True),
        "Capacity": GLib.Variant("d", 100.0),
        "Technology": GLib.Variant("u", 1),
        "WarningLevel": GLib.Variant("u", 1),
        "BatteryLevel": GLib.Variant("u", 1),
        "IconName": GLib.Variant("s", "battery-good-symbolic"),
    }


def ac_props():
    props = battery_props()
    props.update({
        "NativePath": GLib.Variant("s", "AC"),
        "Type": GLib.Variant("u", 1),
        "Online": GLib.Variant("b", bool(state["ac"])),
        "IsPresent": GLib.Variant("b", False),
        "PowerSupply": GLib.Variant("b", True),
        "State": GLib.Variant("u", 0),
        "Percentage": GLib.Variant("d", 0.0),
        "IsRechargeable": GLib.Variant("b", False),
        "IconName": GLib.Variant("s", ""),
    })
    return props


def read_state(path):
    try:
        with open(path, encoding="utf-8") as handle:
            code, percent, ac = handle.read().split()
        return {"state": int(code), "percent": float(percent), "ac": int(ac)}
    except (OSError, ValueError):
        return None


def main():
    state_file = sys.argv[1]
    loop = GLib.MainLoop()
    conn_holder = {}

    def device_call(conn, sender, path, iface, method, params, invocation):
        invocation.return_value(None)

    def device_get(conn, sender, path, iface, prop):
        values = battery_props() if path == PATHS["bat"] else ac_props()
        return values.get(prop)

    def manager_call(conn, sender, path, iface, method, params, invocation):
        if method == "EnumerateDevices":
            invocation.return_value(GLib.Variant("(ao)", ([PATHS["ac"], PATHS["bat"]],)))
        elif method == "GetDisplayDevice":
            invocation.return_value(GLib.Variant("(o)", (PATHS["bat"],)))
        elif method == "GetCriticalAction":
            invocation.return_value(GLib.Variant("(s)", ("HybridSleep",)))

    def manager_get(conn, sender, path, iface, prop):
        return {
            "DaemonVersion": GLib.Variant("s", "1.90.6"),
            "OnBattery": GLib.Variant("b", not state["ac"]),
            "LidIsClosed": GLib.Variant("b", False),
            "LidIsPresent": GLib.Variant("b", False),
        }.get(prop)

    def on_bus(conn, _name):
        conn_holder["conn"] = conn
        dev_info = Gio.DBusNodeInfo.new_for_xml(DEVICE_XML).interfaces[0]
        man_info = Gio.DBusNodeInfo.new_for_xml(MANAGER_XML).interfaces[0]
        conn.register_object("/org/freedesktop/UPower", man_info, manager_call, manager_get, None)
        for path in PATHS.values():
            conn.register_object(path, dev_info, device_call, device_get, None)

    def changed():
        conn = conn_holder.get("conn")
        if conn is None:
            return
        for key, path in PATHS.items():
            values = battery_props() if key == "bat" else ac_props()
            conn.emit_signal(None, path, "org.freedesktop.DBus.Properties", "PropertiesChanged",
                             GLib.Variant("(sa{sv}as)", ("org.freedesktop.UPower.Device", values, [])))
        conn.emit_signal(None, "/org/freedesktop/UPower", "org.freedesktop.DBus.Properties", "PropertiesChanged",
                         GLib.Variant("(sa{sv}as)", ("org.freedesktop.UPower",
                                                     {"OnBattery": GLib.Variant("b", not state["ac"])}, [])))

    def poll():
        new = read_state(state_file)
        if new is not None and new != state:
            state.update(new)
            changed()
        return True

    initial = read_state(state_file)
    if initial:
        state.update(initial)
    Gio.bus_own_name(Gio.BusType.SYSTEM, BUS, Gio.BusNameOwnerFlags.NONE, on_bus, None, None)
    GLib.timeout_add(500, poll)
    loop.run()


if __name__ == "__main__":
    main()
