# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Real pointer and key input through KWin's fake input protocol, spoken
directly (no client library), and screenshots, for the drivers that
tests/install-file/session.sh runs in its private session."""

import os
import socket
import struct
import subprocess
import time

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

    def key(self, code, pause=1.2, modifier=None):
        if modifier:
            self.send(4, 10, struct.pack("II", modifier, 1))
        self.send(4, 10, struct.pack("II", code, 1))
        time.sleep(0.04)
        self.send(4, 10, struct.pack("II", code, 0))
        if modifier:
            self.send(4, 10, struct.pack("II", modifier, 0))
        time.sleep(pause)


ESC, ENTER, SPACE, BACKSPACE, TAB, CTRL, SHIFT = 1, 28, 57, 14, 15, 29, 42
UP, LEFT, RIGHT, DOWN = 103, 105, 106, 108
KEY_A, KEY_K, KEY_L, KEY_S = 30, 37, 38, 31


PICTURES = os.environ.get("SELVARA_AUDIT_PICTURES", "0") == "1"


def shot(out, name):
    """A picture of the virtual screen through Spectacle. KWin's virtual
    output cannot always be captured on a computer with only a proprietary
    graphics driver; pictures are on only when SELVARA_AUDIT_PICTURES=1."""
    if not PICTURES:
        return
    with open(os.path.join(out, "spectacle.log"), "a") as log:
        subprocess.run(["spectacle", "-b", "-n", "-f", "-o", os.path.join(out, f"{name}.png")],
                       stdout=log, stderr=log, timeout=30)
