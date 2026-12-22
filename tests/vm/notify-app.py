#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""A small GTK 4 application that behaves like a chat or mail client when
its notification is clicked (Block 1 item 12), for tests/vm/test-notify-raise.sh.

    notify-app.py APP_ID MODE LOG

MODE says what it does with the click:
  honour  as Thunderbird and GTK applications that read the token: on
          ActivationToken it keeps the token, on ActionInvoked it presents
          its window with that token (gtk_window_set_startup_id), at once
  late    as Discord: it ignores the token and presents its window two
          seconds later, without one, so the compositor refuses and only the
          shell can bring it forward

On SIGUSR1 it sends a notification with a default action and the
desktop-entry hint APP_ID. LOG gets one line per event, with the guest's
wall-clock time in milliseconds: "sent ID", "token ID TOKEN", "action ID NAME",
"present TOKEN".
"""

import signal
import sys
import time

import gi

gi.require_version("Gtk", "4.0")
from gi.repository import Gio, GLib, Gtk  # noqa: E402

APP_ID, MODE, LOG = sys.argv[1], sys.argv[2], sys.argv[3]
log = open(LOG, "a", buffering=1)
tokens = {}
sent = set()


def note(text):
    log.write(f"{time.time() * 1000:.0f} {text}\n")


def on_signal(connection, sender, path, interface, name, params, window):
    if name == "ActivationToken":
        nid, token = params.unpack()
        if nid in sent:
            tokens[nid] = token
            note(f"token {nid} {token}")
    elif name == "ActionInvoked":
        nid, action = params.unpack()
        if nid not in sent:
            return
        note(f"action {nid} {action}")
        if MODE == "honour":
            token = tokens.get(nid, "")
            if token:
                window.set_startup_id(token)
            window.present()
            note(f"present {token or '-'}")
        else:
            def later():
                window.present()
                note("present -")
                return False
            GLib.timeout_add(2000, later)


def send(bus):
    reply = bus.call_sync(
        "org.freedesktop.Notifications", "/org/freedesktop/Notifications",
        "org.freedesktop.Notifications", "Notify",
        GLib.Variant("(susssasa{sv}i)", (APP_ID, 0, "", f"Message for {APP_ID}", "Open the conversation",
                                         ["default", "Open"], {"desktop-entry": GLib.Variant("s", APP_ID)}, 0)),
        GLib.VariantType("(u)"), Gio.DBusCallFlags.NONE, -1, None)
    nid = reply.unpack()[0]
    sent.add(nid)
    note(f"sent {nid}")


def activate(app):
    window = Gtk.ApplicationWindow(application=app, title=f"Test {MODE}")
    window.set_default_size(700, 450)
    window.set_child(Gtk.Label(label=f"{APP_ID} ({MODE})"))
    window.present()
    bus = app.get_dbus_connection()
    bus.signal_subscribe("org.freedesktop.Notifications", "org.freedesktop.Notifications", None,
                         "/org/freedesktop/Notifications", None, Gio.DBusSignalFlags.NONE, on_signal, window)
    GLib.unix_signal_add(GLib.PRIORITY_DEFAULT, signal.SIGUSR1, lambda: (send(bus), True)[1])
    note("ready")


app = Gtk.Application(application_id=APP_ID, flags=Gio.ApplicationFlags.NON_UNIQUE)
app.connect("activate", activate)
app.run([])
