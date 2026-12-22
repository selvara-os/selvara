#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# PackageKit, from the session bus side, the way Settings > Software Update
# asks it (Block 0 item 3): GetUpdates, then UpdatePackages with the
# simulate flag, nothing changed. Prints one line per package signal:
# "<info name> <name>:<arch> <version>" and, on failure, "ERROR <code> <text>".
#
# Usage: pk-sim.py updates              GetUpdates (no filter)
#        pk-sim.py simulate IDFILE      UpdatePackages(ONLY_TRUSTED|SIMULATE)
#                                       with the package ids in IDFILE (one per line)
import sys

from gi.repository import Gio, GLib

INFO = ["unknown", "installed", "available", "low", "enhancement", "normal", "bugfix",
        "important", "security", "blocked", "downloading", "updating", "installing",
        "removing", "cleanup", "obsoleting", "collection-installed",
        "collection-available", "finished", "reinstalling", "downgrading", "preparing",
        "decompressing", "untrusted", "trusted", "unavailable", "critical", "install",
        "remove", "obsolete", "downgrade"]
ONLY_TRUSTED = 1 << 1
SIMULATE = 1 << 2

bus = Gio.bus_get_sync(Gio.BusType.SYSTEM, None)
path = bus.call_sync("org.freedesktop.PackageKit", "/org/freedesktop/PackageKit",
                     "org.freedesktop.PackageKit", "CreateTransaction", None,
                     GLib.VariantType("(o)"), Gio.DBusCallFlags.NONE, -1, None).unpack()[0]
loop = GLib.MainLoop()
status = {"exit": 0}


def on_signal(_conn, _sender, _path, _iface, name, params):
    args = params.unpack()
    if name == "Package":
        # The high bits carry the update severity (PackageKit 1.3).
        info, pid = args[0] & 0xFFFF, args[1]
        fields = pid.split(";")
        label = INFO[info] if info < len(INFO) else str(info)
        print(f"{label} {fields[0]}:{fields[2]} {fields[1]} {pid}", flush=True)
    elif name == "ErrorCode":
        print("ERROR %d %s" % (args[0], args[1].replace("\n", " | ")), flush=True)
        status["exit"] = 2
    elif name == "Finished":
        if args[0] != 1:
            status["exit"] = status["exit"] or 3
        loop.quit()


bus.signal_subscribe("org.freedesktop.PackageKit", "org.freedesktop.PackageKit.Transaction",
                     None, path, None, Gio.DBusSignalFlags.NONE, on_signal)
if sys.argv[1] == "updates":
    bus.call_sync("org.freedesktop.PackageKit", path, "org.freedesktop.PackageKit.Transaction",
                  "GetUpdates", GLib.Variant("(t)", (0,)), None, Gio.DBusCallFlags.NONE, -1, None)
else:
    with open(sys.argv[2], encoding="utf-8") as handle:
        ids = [line.strip() for line in handle if line.strip()]
    bus.call_sync("org.freedesktop.PackageKit", path, "org.freedesktop.PackageKit.Transaction",
                  "UpdatePackages", GLib.Variant("(tas)", (ONLY_TRUSTED | SIMULATE, ids)), None,
                  Gio.DBusCallFlags.NONE, -1, None)
GLib.timeout_add_seconds(900, loop.quit)
loop.run()
sys.exit(status["exit"])
