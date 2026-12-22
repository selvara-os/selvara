#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Records every notification the session's notification server shows, one
# JSON line each (tests/vm/test-b0-notify.sh).
#
# The shell is its own notification server, and Qt delivers a D-Bus call to
# a service of the same connection without the bus, so dbus-monitor never
# sees the shell's own notifications. This script registers as a watcher
# with libnotificationmanager's org.kde.NotificationManager interface (the
# way KDE Connect mirrors notifications); the server then calls
# org.kde.NotificationWatcher.Notify on it over the bus for every
# notification it accepts, with the identifier it gave, which the test
# hands back through InvokeAction as a click would.
# Usage: notify-watch.py LOG_FILE   (runs until stopped; writes LOG_FILE.path)
import json
import sys
import time

import gi

gi.require_version("Gio", "2.0")
from gi.repository import Gio, GLib  # noqa: E402

SERVICE = "org.freedesktop.Notifications"
MANAGER = "org.kde.NotificationManager"
PATHS = ("/org/freedesktop/Notifications", "/NotificationManager")

log_name = sys.argv[1]
log = open(log_name, "a", buffering=1, encoding="utf-8")
bus = Gio.bus_get_sync(Gio.BusType.SESSION, None)


def note(record):
    record["time"] = round(time.time(), 3)
    log.write(json.dumps(record, ensure_ascii=False) + "\n")


def reply(message):
    bus.send_message(Gio.DBusMessage.new_method_reply(message), Gio.DBusSendMessageFlags.NONE)
    return False


def on_message(_connection, message, incoming):
    if (
        incoming
        and message.get_message_type() == Gio.DBusMessageType.METHOD_CALL
        and message.get_interface() == "org.kde.NotificationWatcher"
    ):
        body = message.get_body()
        args = body.unpack() if body is not None else ()
        if message.get_member() == "Notify" and len(args) >= 9:
            hints = args[7] if isinstance(args[7], dict) else {}
            note(
                {
                    "event": "notify",
                    "id": args[0],
                    "app": args[1],
                    "replaces": args[2],
                    "summary": args[4],
                    "body": args[5],
                    "actions": list(args[6]),
                    "desktop-entry": str(hints.get("desktop-entry", "")),
                }
            )
        else:
            note({"event": message.get_member(), "args": [str(a) for a in args]})
        if not message.get_flags() & Gio.DBusMessageFlags.NO_REPLY_EXPECTED:
            GLib.idle_add(reply, message)
        return None
    return message


bus.add_filter(on_message)


def register(_connection, _name, owner):
    for path in PATHS:
        try:
            bus.call_sync(SERVICE, path, MANAGER, "RegisterWatcher", None, None, Gio.DBusCallFlags.NONE, 30000, None)
        except GLib.Error as error:
            # A server that is still starting may answer late; the call
            # reached it and the registration holds.
            if not error.matches(Gio.io_error_quark(), Gio.IOErrorEnum.TIMED_OUT):
                note({"event": "register-failed", "path": path, "error": error.message})
                continue
            note({"event": "register-late", "path": path})
        note({"event": "registered", "path": path, "owner": owner})
        with open(log_name + ".path", "w", encoding="utf-8") as out:
            out.write(path + "\n")
        return
    note({"event": "no-watcher-interface", "owner": owner})


def lost(_connection, _name):
    note({"event": "server-gone"})


Gio.bus_watch_name_on_connection(bus, SERVICE, Gio.BusNameWatcherFlags.NONE, register, lost)
GLib.MainLoop().run()
