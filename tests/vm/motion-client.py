#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""A bare Wayland window for the window motion tests, with no toolkit.

Usage: motion-client.py SECONDS

It draws every size it is given at once, asks for the compositor's title bar
and leaves after SECONDS. It refuses to run on the desktop's own socket.
"""

import array
import os
import select
import socket
import struct
import sys
import time

class Wire:
    def __init__(self):
        name = os.environ["WAYLAND_DISPLAY"]
        if not name.startswith("selvara-test"):
            sys.exit("refusing to run outside a test compositor")
        self.sock = socket.socket(socket.AF_UNIX)
        self.sock.connect(os.path.join(os.environ["XDG_RUNTIME_DIR"], name))
        self.last = 1
        self.buffer = b""

    def new(self):
        self.last += 1
        return self.last

    def send(self, obj, opcode, payload=b"", fd=None):
        data = struct.pack("<II", obj, (8 + len(payload)) << 16 | opcode) + payload
        extra = [] if fd is None else [(socket.SOL_SOCKET, socket.SCM_RIGHTS, array.array("i", [fd]))]
        self.sock.sendmsg([data], extra)

    def events(self, timeout):
        if select.select([self.sock], [], [], timeout)[0]:
            chunk = self.sock.recv(65536)
            if not chunk:
                sys.exit("the compositor went away")
            self.buffer += chunk
        while len(self.buffer) >= 8:
            obj, word = struct.unpack_from("<II", self.buffer)
            size = word >> 16
            if len(self.buffer) < size:
                break
            body, self.buffer = self.buffer[8:size], self.buffer[size:]
            yield obj, word & 0xffff, body


def u(*values):
    return struct.pack("<" + "I" * len(values), *values)


def string(text):
    raw = text.encode() + b"\0"
    return u(len(raw)) + raw + b"\0" * (-len(raw) % 4)


def main():
    lifetime = float(sys.argv[1])
    wire = Wire()
    registry, done = wire.new(), None
    wire.send(1, 1, u(registry))
    done = wire.new()
    wire.send(1, 0, u(done))
    found = {}
    waiting = True
    while waiting:
        for obj, op, body in wire.events(1):
            if obj == registry and op == 0:
                name, length = struct.unpack_from("<II", body)
                interface = body[8:8 + length - 1].decode()
                found[interface] = name
            elif obj == done:
                waiting = False

    def bind(interface, version):
        new = wire.new()
        wire.send(registry, 0, u(found[interface]) + string(interface) + u(version, new))
        return new

    compositor = bind("wl_compositor", 4)
    shm = bind("wl_shm", 1)
    base = bind("xdg_wm_base", 1)
    decorations = bind("zxdg_decoration_manager_v1", 1)
    surface = wire.new()
    wire.send(compositor, 0, u(surface))
    xdg = wire.new()
    wire.send(base, 2, u(xdg, surface))
    top = wire.new()
    wire.send(xdg, 1, u(top))
    wire.send(top, 2, string("Motion probe"))
    wire.send(top, 3, string("motion-probe"))
    decoration = wire.new()
    wire.send(decorations, 1, u(decoration, top))
    wire.send(decoration, 1, u(2))
    wire.send(surface, 6)

    def draw(width, height):
        size = width * height * 4
        fd = os.memfd_create("probe")
        os.write(fd, struct.pack("<I", 0xffe05030) * (width * height))
        pool = wire.new()
        wire.send(shm, 0, u(pool) + u(size), fd)
        buf = wire.new()
        wire.send(pool, 0, u(buf, 0, width, height, width * 4, 0))
        wire.send(pool, 1)
        os.close(fd)
        wire.send(surface, 1, u(buf, 0, 0))
        wire.send(surface, 2, u(0, 0, width, height))
        wire.send(surface, 6)

    start = time.monotonic()
    current = (0, 0)
    wanted = (800, 500)
    while time.monotonic() - start < lifetime:
        for obj, op, body in wire.events(0.002):
            if obj == 1 and op == 0:
                sys.exit(f"protocol error: {body!r}")
            elif obj == base and op == 0:
                wire.send(base, 3, body[:4])
            elif obj == top and op == 0:
                width, height = struct.unpack_from("<II", body)
                wanted = (width or 800, height or 500)
            elif obj == xdg and op == 0:
                wire.send(xdg, 4, body[:4])
                if current == wanted:
                    wire.send(surface, 6)
                else:
                    current = wanted
                    draw(*current)


if __name__ == "__main__":
    main()
