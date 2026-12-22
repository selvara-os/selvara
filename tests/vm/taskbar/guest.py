#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""The guest side of the taskbar layout's screenshots (tests/vm/taskbar/
shots.sh), inside the VM's session: live activities through the same D-Bus
interfaces real applications use (a music player playing a track over
MPRIS, a file transfer at 64% over the job tracker org.kde.JobViewServerV2
that the shell serves), each running until it is stopped; and a press of a
control of the shell through the accessibility tree, by the start of its
name (the live activity's name holds a time that changes).

Usage: guest.py media ART_FILE
       guest.py job DEST_FILE
       guest.py press NAME_PREFIX [SECONDS]
"""

import sys
import time

import gi

gi.require_version("Gio", "2.0")
gi.require_version("Atspi", "2.0")
from gi.repository import Atspi, Gio, GLib  # noqa: E402

MPRIS = """
<node>
  <interface name="org.mpris.MediaPlayer2">
    <method name="Raise"/>
    <method name="Quit"/>
    <property name="Identity" type="s" access="read"/>
    <property name="DesktopEntry" type="s" access="read"/>
    <property name="CanRaise" type="b" access="read"/>
    <property name="CanQuit" type="b" access="read"/>
    <property name="HasTrackList" type="b" access="read"/>
    <property name="SupportedUriSchemes" type="as" access="read"/>
    <property name="SupportedMimeTypes" type="as" access="read"/>
  </interface>
  <interface name="org.mpris.MediaPlayer2.Player">
    <method name="Next"/>
    <method name="Previous"/>
    <method name="Pause"/>
    <method name="PlayPause"/>
    <method name="Stop"/>
    <method name="Play"/>
    <method name="Seek"><arg name="Offset" type="x" direction="in"/></method>
    <method name="SetPosition"><arg name="TrackId" type="o" direction="in"/><arg name="Position" type="x" direction="in"/></method>
    <signal name="Seeked"><arg name="Position" type="x"/></signal>
    <property name="PlaybackStatus" type="s" access="read"/>
    <property name="Metadata" type="a{sv}" access="read"/>
    <property name="Position" type="x" access="read"/>
    <property name="Volume" type="d" access="read"/>
    <property name="Rate" type="d" access="read"/>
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


def media(art):
    bus = Gio.bus_get_sync(Gio.BusType.SESSION, None)
    info = Gio.DBusNodeInfo.new_for_xml(MPRIS)
    started = time.monotonic() - 84
    metadata = GLib.Variant("a{sv}", {
        "mpris:trackid": GLib.Variant("o", "/org/selvara/test/track1"),
        "mpris:length": GLib.Variant("x", 221 * 1000000),
        "xesam:title": GLib.Variant("s", "Northern Pines"),
        "xesam:artist": GLib.Variant("as", ["Halden"]),
        "xesam:album": GLib.Variant("s", "Canopy"),
        "mpris:artUrl": GLib.Variant("s", "file://" + art),
    })
    root = {
        "Identity": GLib.Variant("s", "Music"),
        "DesktopEntry": GLib.Variant("s", "org.kde.elisa"),
        "CanRaise": GLib.Variant("b", False),
        "CanQuit": GLib.Variant("b", False),
        "HasTrackList": GLib.Variant("b", False),
        "SupportedUriSchemes": GLib.Variant("as", []),
        "SupportedMimeTypes": GLib.Variant("as", []),
    }

    def player():
        return {
            "PlaybackStatus": GLib.Variant("s", "Playing"),
            "Metadata": metadata,
            "Position": GLib.Variant("x", int((time.monotonic() - started) * 1000000)),
            "Volume": GLib.Variant("d", 1.0),
            "Rate": GLib.Variant("d", 1.0),
            "MinimumRate": GLib.Variant("d", 1.0),
            "MaximumRate": GLib.Variant("d", 1.0),
            "CanGoNext": GLib.Variant("b", True),
            "CanGoPrevious": GLib.Variant("b", True),
            "CanPlay": GLib.Variant("b", True),
            "CanPause": GLib.Variant("b", True),
            "CanSeek": GLib.Variant("b", True),
            "CanControl": GLib.Variant("b", True),
        }

    def call(connection, sender, path, interface, method, params, invocation):
        invocation.return_value(None)

    def get(connection, sender, path, interface, name):
        props = root if interface == "org.mpris.MediaPlayer2" else player()
        return props.get(name)

    for iface in info.interfaces:
        bus.register_object("/org/mpris/MediaPlayer2", iface, call, get, None)
    Gio.bus_own_name_on_connection(bus, "org.mpris.MediaPlayer2.selvaratest", Gio.BusNameOwnerFlags.NONE, None, None)
    GLib.MainLoop().run()


def job(dest):
    bus = Gio.bus_get_sync(Gio.BusType.SESSION, None)
    reply = bus.call_sync("org.kde.JobViewServer", "/JobViewServer", "org.kde.JobViewServerV2", "requestView",
                          GLib.Variant("(sia{sv})", ("org.kde.dolphin", 3, {})), GLib.VariantType("(o)"),
                          Gio.DBusCallFlags.NONE, -1, None)
    path = reply.unpack()[0]
    total = 3300 * 1024 * 1024
    done = int(total * 0.64)
    props = {
        "title": GLib.Variant("s", "Downloading"),
        "destUrl": GLib.Variant("s", "file://" + dest),
        "percent": GLib.Variant("u", 64),
        "totalBytes": GLib.Variant("t", total),
        "processedBytes": GLib.Variant("t", done),
        "speed": GLib.Variant("t", 18 * 1024 * 1024),
    }
    bus.call_sync("org.kde.JobViewServer", path, "org.kde.JobViewV3", "update", GLib.Variant("(a{sv})", (props,)),
                  None, Gio.DBusCallFlags.NONE, -1, None)
    GLib.MainLoop().run()


def children(node):
    try:
        count = node.get_child_count()
    except GLib.Error:
        return []
    return [child for child in (node.get_child_at_index(i) for i in range(count)) if child is not None]


def matching(node, prefix, depth=0):
    found = []
    if depth > 60:
        return found
    for child in children(node):
        try:
            name = child.get_name() or ""
            if name.startswith(prefix) and child.get_state_set().contains(Atspi.StateType.SHOWING) \
                    and child.get_action_iface() is not None and child.get_action_iface().get_n_actions() > 0:
                found.append(child)
        except GLib.Error:
            continue
        found.extend(matching(child, prefix, depth + 1))
    return found


def press(prefix, seconds):
    deadline = time.time() + seconds
    while time.time() < deadline:
        found = []
        for app in children(Atspi.get_desktop(0)):
            found.extend(matching(app, prefix))
        if found and found[-1].get_action_iface().do_action(0):
            print("pressed %r" % found[-1].get_name())
            return 0
        time.sleep(0.5)
    sys.stderr.write("nothing to press named %r...\n" % prefix)
    return 1


if __name__ == "__main__":
    if sys.argv[1] == "media":
        media(sys.argv[2])
    elif sys.argv[1] == "job":
        job(sys.argv[2])
    elif sys.argv[1] == "press":
        sys.exit(press(sys.argv[2], float(sys.argv[3]) if len(sys.argv) > 3 else 20.0))
    else:
        sys.exit(__doc__)
