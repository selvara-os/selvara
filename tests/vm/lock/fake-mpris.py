#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""A stand-in for a music player on the session bus (org.mpris.MediaPlayer2).

Usage: fake-mpris.py CALLS_FILE [COVER_FILE]
It plays one track; Next, Previous and PlayPause are appended to CALLS_FILE
(and PlayPause toggles Playing and Paused), so a test can see that the lock
screen's buttons reached the player.
"""
import sys

from gi.repository import Gio, GLib

calls = sys.argv[1]
cover = sys.argv[2] if len(sys.argv) > 2 else ""
state = {"status": "Playing"}

XML = """<node>
 <interface name="org.mpris.MediaPlayer2">
  <method name="Raise"/><method name="Quit"/>
  <property name="CanQuit" type="b" access="read"/>
  <property name="CanRaise" type="b" access="read"/>
  <property name="HasTrackList" type="b" access="read"/>
  <property name="Identity" type="s" access="read"/>
  <property name="DesktopEntry" type="s" access="read"/>
 </interface>
 <interface name="org.mpris.MediaPlayer2.Player">
  <method name="Next"/><method name="Previous"/><method name="Pause"/>
  <method name="PlayPause"/><method name="Stop"/><method name="Play"/>
  <property name="PlaybackStatus" type="s" access="read"/>
  <property name="Metadata" type="a{sv}" access="read"/>
  <property name="CanGoNext" type="b" access="read"/>
  <property name="CanGoPrevious" type="b" access="read"/>
  <property name="CanPlay" type="b" access="read"/>
  <property name="CanPause" type="b" access="read"/>
  <property name="CanControl" type="b" access="read"/>
  <property name="CanSeek" type="b" access="read"/>
  <property name="Position" type="x" access="read"/>
  <property name="Volume" type="d" access="read"/>
  <property name="Rate" type="d" access="read"/>
 </interface>
</node>"""


def metadata():
    data = {
        "mpris:trackid": GLib.Variant("o", "/org/test/track1"),
        "xesam:title": GLib.Variant("s", "Test Track"),
        "xesam:artist": GLib.Variant("as", ["Test Artist"]),
        "mpris:length": GLib.Variant("x", 200000000),
    }
    if cover:
        data["mpris:artUrl"] = GLib.Variant("s", "file://" + cover)
    return GLib.Variant("a{sv}", data)


def props(iface):
    if iface == "org.mpris.MediaPlayer2":
        return {"CanQuit": GLib.Variant("b", False), "CanRaise": GLib.Variant("b", False),
                "HasTrackList": GLib.Variant("b", False), "Identity": GLib.Variant("s", "Test Player"),
                "DesktopEntry": GLib.Variant("s", "test-player")}
    return {"PlaybackStatus": GLib.Variant("s", state["status"]), "Metadata": metadata(),
            "CanGoNext": GLib.Variant("b", True), "CanGoPrevious": GLib.Variant("b", True),
            "CanPlay": GLib.Variant("b", True), "CanPause": GLib.Variant("b", True),
            "CanControl": GLib.Variant("b", True), "CanSeek": GLib.Variant("b", False),
            "Position": GLib.Variant("x", 0), "Volume": GLib.Variant("d", 1.0), "Rate": GLib.Variant("d", 1.0)}


def get_property(conn, sender, path, iface, name):
    return props(iface).get(name)


def method_call(conn, sender, path, iface, method, params, invocation):
    if iface.endswith("Player"):
        with open(calls, "a") as out:
            out.write(method + "\n")
        if method == "PlayPause":
            state["status"] = "Paused" if state["status"] == "Playing" else "Playing"
            conn.emit_signal(None, path, "org.freedesktop.DBus.Properties", "PropertiesChanged",
                             GLib.Variant("(sa{sv}as)", ("org.mpris.MediaPlayer2.Player",
                                          {"PlaybackStatus": GLib.Variant("s", state["status"])}, [])))
    invocation.return_value(None)


def on_bus(conn, name):
    info = Gio.DBusNodeInfo.new_for_xml(XML)
    for iface in info.interfaces:
        conn.register_object("/org/mpris/MediaPlayer2", iface, method_call, get_property, None)


Gio.bus_own_name(Gio.BusType.SESSION, "org.mpris.MediaPlayer2.faketest", Gio.BusNameOwnerFlags.NONE, on_bus, None, None)
GLib.MainLoop().run()
