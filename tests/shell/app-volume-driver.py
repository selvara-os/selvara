#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Drives the Control Center's app volume page in the private session of
app-volume-shots.sh: real pointer and key input through KWin's fake input
protocol (spoken directly, no client library), pictures through spectacle.

Usage: app-volume-driver.py OUT NAME STEPS

STEPS is a JSON list; each step is one of
  ["click", x, y]  ["move", x, y]  ["key", code]  ["sleep", seconds]
  ["shot", name]   ["drag", x0, y0, x1, y1]  ["text", "note for the log"]
  ["grab", name]   the picture (the X server of the session, or KWin's)
  ["external", app id, percent]  ["externalmute", app id, "1"|"0"]
                   what another program does to a stream, through the server
  ["stopplayer", app id]  ends a stream
  ["run", [program, argument...]]  starts a program of the session (not waited for)
  ["profilestate", {"active": "performance", "degraded": "lap-detected", "reject": false}]
                   what another program does to the power mode, through the
                   stand-in daemon's state file (FAKE_PROFILES)
  ["pactl", args...]  what another program does to the sound server (a
                   device's volume or mute, the default output), run as
                   pactl in the private session
  ["wheel", amount]  the pointer's wheel at its place; positive scrolls down
                   (the axis request of KWin's fake input protocol; an
                   amount of 15 is one notch)
"""

import json
import os
import socket
import struct
import subprocess
import sys
import time

OUT, NAME, STEPS = sys.argv[1], sys.argv[2], json.loads(sys.argv[3])


class Input:
    def __init__(self):
        self.sock = socket.socket(socket.AF_UNIX)
        self.sock.connect(os.path.join(os.environ["XDG_RUNTIME_DIR"], os.environ["WAYLAND_DISPLAY"]))
        self.buffer = b""
        self.send(1, 1, struct.pack("I", 2))  # wl_display.get_registry
        found = {}
        for obj, opcode, body in self.roundtrip(3):
            if obj == 2 and opcode == 0:
                name, length = struct.unpack_from("II", body)
                interface = body[8:8 + length - 1].decode()
                version = struct.unpack_from("I", body, 8 + (length + 3) // 4 * 4)[0]
                found[interface] = (name, version)
        name, version = found["org_kde_kwin_fake_input"]
        self.send(2, 0, struct.pack("I", name) + self.string("org_kde_kwin_fake_input") + struct.pack("II", min(version, 4), 4))
        self.send(4, 0, self.string("test") + self.string("test"))
        self.roundtrip(5)

    @staticmethod
    def string(text):
        data = text.encode() + b"\0"
        return struct.pack("I", len(data)) + data + b"\0" * (-len(data) % 4)

    def send(self, obj, opcode, body):
        self.sock.sendall(struct.pack("II", obj, (8 + len(body)) << 16 | opcode) + body)

    def roundtrip(self, callback):
        self.send(1, 0, struct.pack("I", callback))  # wl_display.sync
        events = []
        while True:
            while len(self.buffer) >= 8:
                obj, word = struct.unpack_from("II", self.buffer)
                size = word >> 16
                if len(self.buffer) < size:
                    break
                body, self.buffer = self.buffer[8:size], self.buffer[size:]
                if obj == 1 and word & 0xFFFF == 0:
                    raise SystemExit(f"wayland error: {body!r}")
                if obj == callback:
                    return events
                events.append((obj, word & 0xFFFF, body))
            self.buffer += self.sock.recv(4096)

    def move(self, x, y):
        self.send(4, 9, struct.pack("ii", x * 256, y * 256))

    def button(self, code, state):
        self.send(4, 2, struct.pack("II", code, state))

    def click(self, x, y):
        self.move(x, y)
        time.sleep(0.15)
        self.button(0x110, 1)
        time.sleep(0.05)
        self.button(0x110, 0)
        time.sleep(0.8)

    def drag(self, x0, y0, x1, y1):
        self.move(x0, y0)
        time.sleep(0.2)
        self.button(0x110, 1)
        steps = 24
        for i in range(1, steps + 1):
            self.move(round(x0 + (x1 - x0) * i / steps), round(y0 + (y1 - y0) * i / steps))
            time.sleep(0.03)
        time.sleep(0.2)
        self.button(0x110, 0)
        time.sleep(0.8)

    def wheel(self, amount):
        # axis(axis: uint, value: fixed); axis 0 is the vertical one.
        self.send(4, 3, struct.pack("Ii", 0, round(amount * 256)))
        time.sleep(0.8)

    def key(self, code, pause=1.0):
        self.send(4, 10, struct.pack("II", code, 1))
        time.sleep(0.04)
        self.send(4, 10, struct.pack("II", code, 0))
        time.sleep(pause)


def shot(name):
    with open(os.path.join(OUT, "spectacle.log"), "a") as log:
        subprocess.run(["spectacle", "-b", "-n", "-f", "-o", os.path.join(OUT, f"{NAME}-{name}.png")],
                       stdout=log, stderr=log, timeout=60, check=False)


def grab(name):
    """The screen: the X server KWin is a window of, or KWin's ScreenShot2."""
    if os.environ.get("XDISPLAY"):
        subprocess.run(["import", "-display", os.environ["XDISPLAY"], "-window", "root", os.path.join(OUT, f"{NAME}-{name}.png")], check=True)
        return
    import dbus
    bus = dbus.SessionBus()
    iface = dbus.Interface(bus.get_object("org.kde.KWin", "/org/kde/KWin/ScreenShot2"), "org.kde.KWin.ScreenShot2")
    read_end, write_end = os.pipe()
    meta = iface.CaptureScreen("Virtual-0", {"native-resolution": True}, dbus.types.UnixFd(write_end))
    os.close(write_end)
    width, height, stride = int(meta["width"]), int(meta["height"]), int(meta["stride"])
    size = stride * height
    data = bytearray()
    while len(data) < size:
        chunk = os.read(read_end, min(1 << 22, size - len(data)))
        if not chunk:
            break
        data += chunk
    os.close(read_end)
    path = os.path.join(OUT, f"{NAME}-{name}.png")
    subprocess.run(["magick", "-size", f"{width}x{height}", "-depth", "8", "bgra:-", path], input=bytes(data), check=True)


def sink_input(app_id):
    listing = json.loads(subprocess.run(["pactl", "-f", "json", "list", "sink-inputs"], capture_output=True, text=True, check=True).stdout)
    for entry in listing:
        if entry["properties"].get("application.id") == app_id:
            return str(entry["index"])
    raise SystemExit(f"no stream for {app_id}")


pointer = Input()
for step in STEPS:
    kind = step[0]
    if kind == "click":
        pointer.click(step[1], step[2])
    elif kind == "move":
        pointer.move(step[1], step[2])
        time.sleep(0.6)
    elif kind == "drag":
        pointer.drag(*step[1:5])
    elif kind == "key":
        # An optional second number: seconds to wait after the key (1).
        pointer.key(step[1], *step[2:3])
    elif kind == "sleep":
        time.sleep(step[1])
    elif kind == "shot":
        shot(step[1])
    elif kind == "external":
        # What another program does: the volume of a stream, from outside.
        subprocess.run(["pactl", "set-sink-input-volume", sink_input(step[1]), f"{step[2]}%"], check=True)
    elif kind == "externalmute":
        subprocess.run(["pactl", "set-sink-input-mute", sink_input(step[1]), step[2]], check=True)
    elif kind == "stopplayer":
        # PipeWire's server cannot drop a stream: the test player ends.
        subprocess.run(["pkill", "-f", f"property=application.id={step[1]} "], check=True)
    elif kind == "pactl":
        subprocess.run(["pactl", *[str(part) for part in step[1:]]], check=True)
        time.sleep(0.6)
    elif kind == "wheel":
        pointer.wheel(step[1])
    elif kind == "profilestate":
        # What another program does to the power mode: the stand-in daemon
        # (fake-power-profiles.py) reads its state file again and tells it.
        path = os.environ["FAKE_PROFILES"]
        with open(path, encoding="utf-8") as stream:
            state = json.load(stream)
        state.update(step[1])
        with open(path, "w", encoding="utf-8") as stream:
            json.dump(state, stream)
    elif kind == "run":
        # A program of the session (a Settings page of SETTINGS_DEB), its
        # output in the log, not waited for.
        pkg = os.environ.get("SETTINGS_PKG", "")
        env = dict(os.environ)
        env["QT_PLUGIN_PATH"] = pkg + "/usr/lib/x86_64-linux-gnu/qt6/plugins:" + env.get("QT_PLUGIN_PATH", "")
        env["XDG_DATA_DIRS"] = pkg + "/usr/share:" + env.get("XDG_DATA_DIRS", "")
        env["QT_QUICK_CONTROLS_STYLE"] = "org.selvara.controls"
        env["QT_QPA_PLATFORM"] = "wayland"
        with open(os.path.join(OUT, f"{NAME}-run.log"), "a") as log:
            subprocess.Popen(step[1], env=env, stdout=log, stderr=log, start_new_session=True)
    elif kind == "grab":
        grab(step[1])
    elif kind == "text":
        print(step[1])
