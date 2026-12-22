#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""A stand-in for power-profiles-daemon on a bus of its own, for pictures and
checks of the power mode (ADR-0945). It refuses to start unless
DBUS_SYSTEM_BUS_ADDRESS names a private bus, so the real daemon and the real
system bus are never touched.

Usage: fake-power-profiles.py STATE.json

STATE.json is {"active": "balanced", "profiles": ["power-saver", "balanced",
"performance"], "degraded": "", "inhibited": "", "reject": false}. The file
is read again when it changes and the changes are told on the bus as the
daemon tells them. A Set of ActiveProfile from a client changes "active" for
good (in memory and in the file) unless "reject" is true, in which case the
client gets an access error, as with a refusing policy. The daemon is on the
bus under both of its names, org.freedesktop.UPower.PowerProfiles and
net.hadess.PowerProfiles.
"""
import json
import os
import sys

import dbus
import dbus.mainloop.glib
import dbus.service
from gi.repository import GLib

NAMES = {
    "org.freedesktop.UPower.PowerProfiles": "/org/freedesktop/UPower/PowerProfiles",
    "net.hadess.PowerProfiles": "/net/hadess/PowerProfiles",
}
PROPS = "org.freedesktop.DBus.Properties"


class Daemon(dbus.service.Object):
    def __init__(self, bus, interface, path, shared):
        super().__init__(bus, path)
        self.interface = interface
        self.shared = shared

    def values(self):
        state = self.shared["state"]
        profiles = dbus.Array(
            [dbus.Dictionary({"Profile": dbus.String(p), "Driver": dbus.String("placeholder")}, signature="sv") for p in state["profiles"]],
            signature="a{sv}",
        )
        return {
            "ActiveProfile": dbus.String(state["active"]),
            "Profiles": profiles,
            "PerformanceDegraded": dbus.String(state.get("degraded", "")),
            "PerformanceInhibited": dbus.String(state.get("inhibited", "")),
            "Version": dbus.String("0.30"),
            "Actions": dbus.Array([], signature="s"),
        }

    @dbus.service.method(PROPS, in_signature="ss", out_signature="v")
    def Get(self, interface, name):
        return self.values()[name]

    @dbus.service.method(PROPS, in_signature="s", out_signature="a{sv}")
    def GetAll(self, interface):
        return dbus.Dictionary(self.values(), signature="sv") if interface == self.interface else dbus.Dictionary(signature="sv")

    @dbus.service.method(PROPS, in_signature="ssv")
    def Set(self, interface, name, value):
        state = self.shared["state"]
        if name != "ActiveProfile" or str(value) not in state["profiles"]:
            raise dbus.exceptions.DBusException("net.hadess.PowerProfiles.Error.NotFound", "no such mode")
        if state.get("reject"):
            raise dbus.exceptions.DBusException("org.freedesktop.DBus.Error.AccessDenied", "not allowed")
        self.shared["set"](str(value))

    @dbus.service.signal(PROPS, signature="sa{sv}as")
    def PropertiesChanged(self, interface, changed, invalidated):
        pass


def main():
    address = os.environ.get("DBUS_SYSTEM_BUS_ADDRESS", "")
    if not address or address.startswith("unix:path=/run/dbus"):
        sys.exit("refusing to run without a private DBUS_SYSTEM_BUS_ADDRESS")
    state_file = sys.argv[1]
    dbus.mainloop.glib.DBusGMainLoop(set_as_default=True)
    bus = dbus.SystemBus()
    shared = {"state": {"active": "balanced", "profiles": ["power-saver", "balanced", "performance"]}}
    daemons = []
    seen = {"mtime": 0}

    def tell(changed):
        for daemon in daemons:
            values = daemon.values()
            daemon.PropertiesChanged(daemon.interface, dbus.Dictionary({k: values[k] for k in changed}, signature="sv"), dbus.Array([], signature="s"))

    def set_active(value):
        shared["state"]["active"] = value
        with open(state_file, "w", encoding="utf-8") as stream:
            json.dump(shared["state"], stream)
        seen["mtime"] = os.stat(state_file).st_mtime_ns
        tell(["ActiveProfile"])

    shared["set"] = set_active

    def reload():
        try:
            mtime = os.stat(state_file).st_mtime_ns
        except OSError:
            return True
        if mtime == seen["mtime"]:
            return True
        seen["mtime"] = mtime
        with open(state_file, encoding="utf-8") as stream:
            fresh = json.load(stream)
        before = dict(shared["state"])
        shared["state"] = fresh
        changed = [key for key, name in (("active", "ActiveProfile"), ("profiles", "Profiles"), ("degraded", "PerformanceDegraded"),
                                         ("inhibited", "PerformanceInhibited")) if before.get(key, "" if key != "profiles" else []) != fresh.get(key, "" if key != "profiles" else [])]
        names = {"active": "ActiveProfile", "profiles": "Profiles", "degraded": "PerformanceDegraded", "inhibited": "PerformanceInhibited"}
        if changed:
            tell([names[key] for key in changed])
        return True

    reload()
    for interface, path in NAMES.items():
        daemons.append(Daemon(bus, interface, path, shared))
    names = [dbus.service.BusName(name, bus) for name in NAMES]
    GLib.timeout_add(300, reload)
    print("fake power-profiles-daemon on", address, flush=True)
    GLib.MainLoop().run()
    del names


if __name__ == "__main__":
    main()
