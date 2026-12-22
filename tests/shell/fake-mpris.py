#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""A silent stand-in for a media player on the session bus of a throw-away
session, for pictures of the Control Center's media card (ADR-0948).

Usage: fake-mpris.py ART

ART is a picture file ("a good cover"), "none" (the player gives no cover) or
"broken" (the player names a cover file that is not there). It plays nothing:
it only says it is playing a track, 1 minute into a 3 minute one. It refuses
to run on a bus that is not a private one made for tests.
"""
import os
import sys

import dbus
import dbus.mainloop.glib
import dbus.service
from gi.repository import GLib

ROOT = "org.mpris.MediaPlayer2"
PLAYER = "org.mpris.MediaPlayer2.Player"
PROPS = "org.freedesktop.DBus.Properties"


class Fake(dbus.service.Object):
    def __init__(self, bus, art):
        super().__init__(bus, "/org/mpris/MediaPlayer2")
        meta = {
            "mpris:trackid": dbus.ObjectPath("/fake/track/1"),
            "mpris:length": dbus.Int64(180 * 1000000),
            "xesam:title": dbus.String("Canopy Hours"),
            "xesam:artist": dbus.Array([dbus.String("The Understory")], signature="s"),
            "xesam:album": dbus.String("Forest Floor"),
        }
        if art == "broken":
            meta["mpris:artUrl"] = dbus.String("file:///nonexistent/selvara-test/cover.png")
        elif art != "none":
            meta["mpris:artUrl"] = dbus.String("file://" + os.path.abspath(art))
        self.values = {
            ROOT: {
                "CanQuit": dbus.Boolean(False),
                "CanRaise": dbus.Boolean(False),
                "HasTrackList": dbus.Boolean(False),
                "Identity": dbus.String("Test Player"),
                "DesktopEntry": dbus.String("test-player"),
                "SupportedUriSchemes": dbus.Array([], signature="s"),
                "SupportedMimeTypes": dbus.Array([], signature="s"),
            },
            PLAYER: {
                "PlaybackStatus": dbus.String("Playing"),
                "Metadata": dbus.Dictionary(meta, signature="sv"),
                "Position": dbus.Int64(60 * 1000000),
                "Rate": dbus.Double(1.0),
                "Volume": dbus.Double(1.0),
                "CanGoNext": dbus.Boolean(True),
                "CanGoPrevious": dbus.Boolean(True),
                "CanPlay": dbus.Boolean(True),
                "CanPause": dbus.Boolean(True),
                "CanSeek": dbus.Boolean(True),
                "CanControl": dbus.Boolean(True),
            },
        }

    @dbus.service.method(PROPS, in_signature="ss", out_signature="v")
    def Get(self, interface, name):
        return self.values[interface][name]

    @dbus.service.method(PROPS, in_signature="s", out_signature="a{sv}")
    def GetAll(self, interface):
        return dbus.Dictionary(self.values.get(interface, {}), signature="sv")

    @dbus.service.method(PROPS, in_signature="ssv")
    def Set(self, interface, name, value):
        pass

    @dbus.service.method(PLAYER)
    def PlayPause(self):
        pass

    @dbus.service.method(PLAYER)
    def Next(self):
        pass

    @dbus.service.method(PLAYER)
    def Previous(self):
        pass

    @dbus.service.method(PLAYER, in_signature="ox")
    def SetPosition(self, track, position):
        pass


def main():
    address = os.environ.get("DBUS_SESSION_BUS_ADDRESS", "")
    # The throw-away session of app-volume-shots.sh listens on a socket in /tmp;
    # the real session's bus is under /run/user.
    if "/tmp/" not in address:
        sys.exit("refusing to run on a bus that is not a throw-away one")
    dbus.mainloop.glib.DBusGMainLoop(set_as_default=True)
    bus = dbus.SessionBus()
    name = dbus.service.BusName(ROOT + ".fake", bus)
    Fake(bus, sys.argv[1])
    GLib.MainLoop().run()
    del name


if __name__ == "__main__":
    main()
