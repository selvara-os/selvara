#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Drives the pointer of a test compositor through KWin's fake input and saves
pictures of a strip of the screen on the way, for frame-by-frame checks of the
taskbar (tests/perf/shell-isolated.sh starts such a session).

Usage: dock-drag.py STEP...
  move:X,Y  glide:X,Y,MS  press  release  sleep:MS  grab:on|off
  key:CODE  text:LETTERS
"grab" tells window-grab-probe.cpp, loaded into the shell, to take pictures
of the bar ($WINDOW_GRAB).
Refuses to run on the desktop's own socket.
"""

import os
import socket
import struct
import sys
import time


# Linux key codes of the letters (a US layout).
LETTERS = dict(zip("qwertyuiopasdfghjklzxcvbnm",
                   [*range(16, 26), *range(30, 39), *range(44, 51)]))


class Pointer:
    def __init__(self):
        name = os.environ["WAYLAND_DISPLAY"]
        if not name.startswith("selvara-test"):
            sys.exit("refusing to run outside a test compositor")
        self.sock = socket.socket(socket.AF_UNIX)
        self.sock.connect(os.path.join(os.environ["XDG_RUNTIME_DIR"], name))
        self.send(1, 1, struct.pack("<I", 2))
        self.send(1, 0, struct.pack("<I", 3))
        found, buffer, done = None, b"", False
        while not done:
            buffer += self.sock.recv(65536)
            while len(buffer) >= 8:
                obj, word = struct.unpack_from("<II", buffer)
                size = word >> 16
                if len(buffer) < size:
                    break
                body, buffer = buffer[8:size], buffer[size:]
                if obj == 2 and word & 0xffff == 0:
                    number, length = struct.unpack_from("<II", body)
                    if body[8:8 + length - 1] == b"org_kde_kwin_fake_input":
                        found = number
                elif obj == 3:
                    done = True
        if found is None:
            sys.exit("no fake input")
        self.send(2, 0, struct.pack("<I", found) + self.string("org_kde_kwin_fake_input") + struct.pack("<II", 4, 4))
        self.send(4, 0, self.string("dock-drag") + self.string("test"))
        self.at = (0.0, 0.0)

    @staticmethod
    def string(text):
        raw = text.encode() + b"\0"
        return struct.pack("<I", len(raw)) + raw + b"\0" * (-len(raw) % 4)

    def send(self, obj, opcode, payload=b""):
        self.sock.sendall(struct.pack("<II", obj, (8 + len(payload)) << 16 | opcode) + payload)

    def move(self, x, y):
        self.at = (x, y)
        self.send(4, 9, struct.pack("<ii", int(x * 256), int(y * 256)))

    def key(self, code):
        for state in (1, 0):
            self.send(4, 10, struct.pack("<II", code, state))
            time.sleep(0.03)

    def button(self, state):
        self.send(4, 2, struct.pack("<II", 0x110, state))


def main():
    pointer = Pointer()
    for word in sys.argv[1:]:
        name, _, rest = word.partition(":")
        if name == "move":
            pointer.move(*map(float, rest.split(",")))
            time.sleep(0.05)
        elif name == "glide":
            x, y, ms = map(float, rest.split(","))
            fx, fy = pointer.at
            begin = time.monotonic()
            share = 0.0
            while share < 1.0:
                share = min(1.0, (time.monotonic() - begin) / (ms / 1000))
                pointer.move(fx + (x - fx) * share, fy + (y - fy) * share)
                time.sleep(0.008)
        elif name in ("press", "release"):
            pointer.button(1 if name == "press" else 0)
            time.sleep(0.02)
        elif name == "key":
            # A Linux key code (input-event-codes.h).
            pointer.key(int(rest))
        elif name == "text":
            for letter in rest:
                pointer.key(LETTERS[letter])
        elif name == "sleep":
            time.sleep(float(rest) / 1000)
        elif name == "grab":
            # window-grab-probe: pictures are taken while this file exists.
            flag = os.path.join(os.environ["WINDOW_GRAB"], "on")
            if rest == "on":
                open(flag, "w").close()
            else:
                os.unlink(flag)
        else:
            sys.exit(f"unknown step {word}")


if __name__ == "__main__":
    main()
