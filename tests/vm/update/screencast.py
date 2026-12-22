#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Asks the ScreenCast portal for a monitor, as an application does:
CreateSession, SelectSources (monitor), Start. Start shows the picker; the
test accepts it. Runs in the guest's session.

Prints "starting" just before Start (the test then looks at the screen),
and "node=<PipeWire node id>" when the portal answers with a stream.
Exit status 0 with a node, 1 otherwise (refused, cancelled or no answer in
SECONDS, default 90).

Usage: screencast.py [SECONDS]
"""

import sys

import gi

gi.require_version("Gio", "2.0")
from gi.repository import Gio, GLib  # noqa: E402

PORTAL = "org.freedesktop.portal.Desktop"
PATH = "/org/freedesktop/portal/desktop"
IFACE = "org.freedesktop.portal.ScreenCast"

bus = Gio.bus_get_sync(Gio.BusType.SESSION)
sender = bus.get_unique_name()[1:].replace(".", "_")
loop = GLib.MainLoop()
counter = 0
limit = float(sys.argv[1]) if len(sys.argv) > 1 else 90.0


def request(method, build, wait_marker=None):
    """Calls METHOD(build(token)) and returns the (code, results) of the
    Response signal of its request."""
    global counter
    counter += 1
    token = "n21%d" % counter
    answer = {}

    def on_response(_c, _s, _p, _i, _m, params):
        answer["value"] = (params[0], params[1])
        loop.quit()

    sub = bus.signal_subscribe(PORTAL, "org.freedesktop.portal.Request", "Response", "%s/request/%s/%s" % (PATH, sender, token), None, Gio.DBusSignalFlags.NONE, on_response)
    GLib.timeout_add_seconds(int(limit), loop.quit)
    if wait_marker:
        print(wait_marker, flush=True)
    bus.call_sync(PORTAL, PATH, IFACE, method, build(token), None, Gio.DBusCallFlags.NONE, -1, None)
    if "value" not in answer:
        loop.run()
    bus.signal_unsubscribe(sub)
    return answer.get("value", (None, {}))


def options(token, **extra):
    values = {"handle_token": GLib.Variant("s", token)}
    values.update(extra)
    return values


code, results = request("CreateSession", lambda t: GLib.Variant("(a{sv})", (options(t, session_handle_token=GLib.Variant("s", "n21session")),)))
if code != 0:
    print("CreateSession failed: %s" % code)
    sys.exit(1)
session = results["session_handle"]
code, _ = request("SelectSources", lambda t: GLib.Variant("(oa{sv})", (session, options(t, types=GLib.Variant("u", 1), multiple=GLib.Variant("b", False)))))
if code != 0:
    print("SelectSources failed: %s" % code)
    sys.exit(1)
code, results = request("Start", lambda t: GLib.Variant("(osa{sv})", (session, "", options(t))), wait_marker="starting")
if code != 0:
    print("Start answered %s (1 is cancelled by the user, 2 is another end)" % code)
    sys.exit(1)
streams = results.get("streams", [])
if not streams:
    print("no stream")
    sys.exit(1)
print("node=%d" % streams[0][0], flush=True)
sys.exit(0)
