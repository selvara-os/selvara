#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Keys and pointer for the private capture session, over KWin's fake input.

Each argument is one step:
  @META+SPACE        a key combination
  text:hello         typed text (lower case letters, digits, a few signs)
  move:X,Y           the pointer, in logical pixels
  click:X,Y          a left click there; rclick:X,Y a right click
  wheel:N            N notches of the wheel (negative: away from the user)
  wait:S             seconds
"""

import os
import socket
import struct
import sys
import time

KEYS = {"RET": 28, "ESC": 1, "TAB": 15, "SPACE": 57, "BACKSPACE": 14, "UP": 103, "DOWN": 108,
        "LEFT": 105, "RIGHT": 106, "META": 125, "CTRL": 29, "SHIFT": 42, "ALT": 56, "F4": 62}
CODES = {}
for row, start in (("1234567890-=", 2), ("qwertyuiop", 16), ("asdfghjkl", 30), ("zxcvbnm,./", 44)):
    for offset, char in enumerate(row):
        CODES[char] = (start + offset, False)
        KEYS.setdefault(char.upper(), start + offset)
CODES[" "] = (57, False)
CODES["%"] = (CODES["5"][0], True)


def main(steps):
    sock = socket.socket(socket.AF_UNIX)
    sock.connect(os.path.join(os.environ["XDG_RUNTIME_DIR"], os.environ["WAYLAND_DISPLAY"]))

    def send(obj, opcode, payload=b""):
        sock.sendall(struct.pack("<II", obj, ((8 + len(payload)) << 16) | opcode) + payload)

    def string(text):
        data = text.encode() + b"\0"
        return struct.pack("<I", len(data)) + data + b"\0" * (-len(data) % 4)

    # wl_display.get_registry (object 2) and a sync (object 3).
    send(1, 1, struct.pack("<I", 2))
    send(1, 0, struct.pack("<I", 3))
    buffer = b""
    name = None
    done = False
    while not done:
        buffer += sock.recv(65536)
        while len(buffer) >= 8:
            obj, word = struct.unpack_from("<II", buffer)
            length = word >> 16
            if len(buffer) < length:
                break
            body, buffer = buffer[8:length], buffer[length:]
            if obj == 2 and word & 0xffff == 0:
                number, size = struct.unpack_from("<II", body)
                if body[8:8 + size - 1] == b"org_kde_kwin_fake_input":
                    name = number
                    version = struct.unpack_from("<I", body, 8 + (size + 3) // 4 * 4)[0]
            if obj == 3:
                done = True
    if name is None:
        sys.exit("the compositor offers no fake input")
    send(2, 0, struct.pack("<I", name) + string("org_kde_kwin_fake_input") + struct.pack("<II", min(version, 4), 4))
    send(4, 0, string("capture") + string("slides"))

    def key(code, state):
        send(4, 10, struct.pack("<II", code, state))
        time.sleep(0.03)

    def move(x, y):
        send(4, 9, struct.pack("<ii", int(x * 256), int(y * 256)))
        time.sleep(0.05)

    def button(code):
        for state in (1, 0):
            send(4, 2, struct.pack("<II", code, state))
            time.sleep(0.06)

    for step in steps:
        if step.startswith("@"):
            codes = [KEYS[part] for part in step[1:].split("+")]
            for code in codes:
                key(code, 1)
            for code in reversed(codes):
                key(code, 0)
        elif step.startswith("text:"):
            for char in step[5:]:
                code, shift = CODES[char]
                if shift:
                    key(42, 1)
                key(code, 1)
                key(code, 0)
                if shift:
                    key(42, 0)
        elif step.startswith(("move:", "click:", "rclick:")):
            kind, _, place = step.partition(":")
            x, y = (float(v) for v in place.split(","))
            move(x - 2, y - 2)
            move(x, y)
            if kind != "move":
                button(0x110 if kind == "click" else 0x111)
        elif step.startswith("wheel:"):
            count = int(step[6:])
            for _ in range(abs(count)):
                send(4, 3, struct.pack("<Ii", 0, (15 if count > 0 else -15) * 256))
                time.sleep(0.1)
        elif step.startswith("wait:"):
            time.sleep(float(step[5:]))
        else:
            sys.exit("unknown step " + step)
    time.sleep(0.4)


if __name__ == "__main__":
    main(sys.argv[1:])
