#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""A minimal MPRIS media player for testing the shell's media controls in
the dev VM. Run inside the guest session:

    python3 fake-mpris-player.py

It owns org.mpris.MediaPlayer2.DevTest, reports a track as playing and
toggles between Playing and Paused on PlayPause. Needs python3-dbus and
python3-gi (both in the Debian cloud image).
"""

import dbus
import dbus.mainloop.glib
import dbus.service
from gi.repository import GLib

ROOT = "org.mpris.MediaPlayer2"
PLAYER = "org.mpris.MediaPlayer2.Player"
PROPS = "org.freedesktop.DBus.Properties"


class FakePlayer(dbus.service.Object):
    def __init__(self, bus):
        super().__init__(bus, "/org/mpris/MediaPlayer2")
        self.status = "Playing"

    def player_properties(self):
        return {
            "PlaybackStatus": dbus.String(self.status),
            "Metadata": dbus.Dictionary({
                "mpris:trackid": dbus.ObjectPath("/org/mpris/MediaPlayer2/Track/1"),
                "xesam:title": dbus.String("Test Track"),
                "xesam:artist": dbus.Array([dbus.String("Dev VM")], signature="s"),
            }, signature="sv"),
            "CanPlay": True, "CanPause": True, "CanGoNext": True, "CanGoPrevious": True,
        }

    @dbus.service.method(PROPS, in_signature="ss", out_signature="v")
    def Get(self, interface, name):
        return self.GetAll(interface)[name]

    @dbus.service.method(PROPS, in_signature="s", out_signature="a{sv}")
    def GetAll(self, interface):
        if interface == ROOT:
            return {"Identity": dbus.String("Dev Test Player"), "CanQuit": False, "CanRaise": False}
        return self.player_properties()

    @dbus.service.signal(PROPS, signature="sa{sv}as")
    def PropertiesChanged(self, interface, changed, invalidated):
        pass

    @dbus.service.method(PLAYER)
    def PlayPause(self):
        self.status = "Paused" if self.status == "Playing" else "Playing"
        self.PropertiesChanged(PLAYER, {"PlaybackStatus": self.status}, [])

    @dbus.service.method(PLAYER)
    def Next(self):
        pass

    @dbus.service.method(PLAYER)
    def Previous(self):
        pass


dbus.mainloop.glib.DBusGMainLoop(set_as_default=True)
session = dbus.SessionBus()
name = dbus.service.BusName("org.mpris.MediaPlayer2.DevTest", session)
player = FakePlayer(session)
GLib.MainLoop().run()
