#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""A stand-in media player on the session bus, so the shell's Island has
something playing to show without an audio file or a real player in the VM
(tests/vm/verify-others.sh, the Island's expanded view).

Owns org.mpris.MediaPlayer2.selvaraverify and answers what the shell's MPRIS
client asks: PlaybackStatus, Metadata (title, artist, a track id) and the
control methods. Runs until it is killed or gives up after ten minutes.

Usage (in the guest's session): mpris-fake.py ["Title"] ["Artist"]
"""

import sys
import time

import gi

gi.require_version("Gio", "2.0")
from gi.repository import Gio, GLib  # noqa: E402

NAME = "org.mpris.MediaPlayer2.selvaraverify"
PATH = "/org/mpris/MediaPlayer2"

XML = """
<node>
  <interface name="org.mpris.MediaPlayer2">
    <method name="Raise"/>
    <method name="Quit"/>
    <property name="Identity" type="s" access="read"/>
    <property name="CanQuit" type="b" access="read"/>
    <property name="CanRaise" type="b" access="read"/>
    <property name="HasTrackList" type="b" access="read"/>
    <property name="DesktopEntry" type="s" access="read"/>
  </interface>
  <interface name="org.mpris.MediaPlayer2.Player">
    <method name="Next"/>
    <method name="Previous"/>
    <method name="Pause"/>
    <method name="PlayPause"/>
    <method name="Stop"/>
    <method name="Play"/>
    <method name="Seek"><arg direction="in" type="x" name="Offset"/></method>
    <method name="SetPosition"><arg direction="in" type="o" name="TrackId"/><arg direction="in" type="x" name="Position"/></method>
    <method name="OpenUri"><arg direction="in" type="s" name="Uri"/></method>
    <property name="PlaybackStatus" type="s" access="read"/>
    <property name="LoopStatus" type="s" access="readwrite"/>
    <property name="Rate" type="d" access="readwrite"/>
    <property name="Shuffle" type="b" access="readwrite"/>
    <property name="Metadata" type="a{sv}" access="read"/>
    <property name="Volume" type="d" access="readwrite"/>
    <property name="Position" type="x" access="read"/>
    <property name="MinimumRate" type="d" access="read"/>
    <property name="MaximumRate" type="d" access="read"/>
    <property name="CanGoNext" type="b" access="read"/>
    <property name="CanGoPrevious" type="b" access="read"/>
    <property name="CanPlay" type="b" access="read"/>
    <property name="CanPause" type="b" access="read"/>
    <property name="CanSeek" type="b" access="read"/>
    <property name="CanControl" type="b" access="read"/>
  </interface>
</node>
"""

TITLE = sys.argv[1] if len(sys.argv) > 1 else "Prova dell'Isola"
ARTIST = sys.argv[2] if len(sys.argv) > 2 else "SelvaraOS"

node = Gio.DBusNodeInfo.new_for_xml(XML)
started = time.time()


def metadata():
    return {
        "mpris:trackid": GLib.Variant("o", "/org/selvara/track/1"),
        "mpris:length": GLib.Variant("x", 240 * 1000 * 1000),
        "xesam:title": GLib.Variant("s", TITLE),
        "xesam:artist": GLib.Variant("as", [ARTIST]),
    }


def on_call(connection, sender, path, interface, method, parameters, invocation):
    if method in ("Play", "Pause", "PlayPause", "Stop", "Next", "Previous", "Seek",
                  "SetPosition", "OpenUri", "Raise", "Quit"):
        invocation.return_value(None)
        return
    invocation.return_value(None)


def on_get(connection, sender, path, interface, name):
    values = {
        "Identity": GLib.Variant("s", "Prova"),
        "DesktopEntry": GLib.Variant("s", "selvaraverify"),
        "CanQuit": GLib.Variant("b", False),
        "CanRaise": GLib.Variant("b", False),
        "HasTrackList": GLib.Variant("b", False),
        "PlaybackStatus": GLib.Variant("s", "Playing"),
        "LoopStatus": GLib.Variant("s", "None"),
        "Rate": GLib.Variant("d", 1.0),
        "Shuffle": GLib.Variant("b", False),
        "Volume": GLib.Variant("d", 1.0),
        "Position": GLib.Variant("x", 30 * 1000 * 1000),
        "MinimumRate": GLib.Variant("d", 1.0),
        "MaximumRate": GLib.Variant("d", 1.0),
        "CanGoNext": GLib.Variant("b", True),
        "CanGoPrevious": GLib.Variant("b", True),
        "CanPlay": GLib.Variant("b", True),
        "CanPause": GLib.Variant("b", True),
        "CanSeek": GLib.Variant("b", True),
        "CanControl": GLib.Variant("b", True),
    }
    if name == "Metadata":
        return GLib.Variant("a{sv}", metadata())
    return values.get(name, None)


def on_bus_acquired(connection, name):
    for interface in node.interfaces:
        connection.register_object(PATH, interface, on_call, on_get, None)
    print("mpris-fake: playing on the session bus", flush=True)


loop = GLib.MainLoop()
Gio.bus_own_name(Gio.BusType.SESSION, NAME, Gio.BusNameOwnerFlags.NONE,
                 on_bus_acquired, None, None)
GLib.timeout_add_seconds(600, lambda: loop.quit() or False)
loop.run()
