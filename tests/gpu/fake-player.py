#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""A stand-in media player on the session bus (MPRIS), for looking at the
Activity Island's player without sound: a title, an artist, a cover, a
length and a place in the track that moves.

Usage: fake-player.py [COVER-FILE]
"""
import sys
import time

import dbus
import dbus.mainloop.glib
import dbus.service
from gi.repository import GLib

ROOT = "org.mpris.MediaPlayer2"
PLAYER = "org.mpris.MediaPlayer2.Player"
PROPERTIES = "org.freedesktop.DBus.Properties"
LENGTH = 129_000_000


class Player(dbus.service.Object):
    def __init__(self, bus, cover):
        super().__init__(bus, "/org/mpris/MediaPlayer2")
        self.playing = True
        self.started = time.monotonic()
        self.before = 6.0
        self.cover = cover

    def position(self):
        played = self.before + (time.monotonic() - self.started if self.playing else 0)
        return dbus.Int64(int(played * 1e6) % LENGTH)

    def all(self, interface):
        if interface == ROOT:
            return {"Identity": "Test Player", "DesktopEntry": "vlc", "CanQuit": False, "CanRaise": False}
        metadata = dbus.Dictionary({
            "mpris:trackid": dbus.ObjectPath("/org/selvara/test/track/1"),
            "mpris:length": dbus.Int64(LENGTH),
            "xesam:title": "Morning Field Recording",
            "xesam:artist": dbus.Array(["Selvara Test Ensemble"], signature="s"),
        }, signature="sv")
        if self.cover:
            metadata["mpris:artUrl"] = "file://" + self.cover
        return {"PlaybackStatus": "Playing" if self.playing else "Paused", "Metadata": metadata,
                "Position": self.position(), "CanPlay": True, "CanPause": True,
                "CanGoNext": True, "CanGoPrevious": True, "CanSeek": False, "CanControl": True}

    @dbus.service.method(PROPERTIES, in_signature="ss", out_signature="v")
    def Get(self, interface, name):
        return self.all(interface)[name]

    @dbus.service.method(PROPERTIES, in_signature="s", out_signature="a{sv}")
    def GetAll(self, interface):
        return self.all(interface)

    @dbus.service.signal(PROPERTIES, signature="sa{sv}as")
    def PropertiesChanged(self, interface, changed, invalidated):
        pass

    @dbus.service.method(PLAYER)
    def PlayPause(self):
        if self.playing:
            self.before += time.monotonic() - self.started
        else:
            self.started = time.monotonic()
        self.playing = not self.playing
        self.PropertiesChanged(PLAYER, {"PlaybackStatus": "Playing" if self.playing else "Paused"}, [])

    @dbus.service.method(PLAYER)
    def Next(self):
        pass

    @dbus.service.method(PLAYER)
    def Previous(self):
        pass


def main():
    dbus.mainloop.glib.DBusGMainLoop(set_as_default=True)
    bus = dbus.SessionBus()
    name = dbus.service.BusName("org.mpris.MediaPlayer2.selvaratest", bus)
    player = Player(bus, sys.argv[1] if len(sys.argv) > 1 else "")
    GLib.MainLoop().run()
    del name, player


if __name__ == "__main__":
    main()
