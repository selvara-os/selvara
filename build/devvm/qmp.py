#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Minimal QMP client used by the dev VM and test scripts.

Usage: qmp.py SOCKET COMMAND [JSON_ARGUMENTS]
       qmp.py SOCKET pointer-sweep '{"from": [X, Y], "to": [X, Y],
                                     "seconds": S, "screen": [W, H]}'

Connects to a QEMU QMP unix socket, negotiates capabilities, runs one
command and prints its "return" value as JSON. Exits non-zero when QEMU
reports an error. pointer-sweep moves the absolute pointer in a straight
line at about 120 steps per second over one connection, as a hand would
(make smoke's frame pacing check). Uses only the Python standard library.
"""

import time

import json
import socket
import sys


def read_message(stream):
    """Read QMP messages until one that is not an asynchronous event."""
    while True:
        line = stream.readline()
        if not line:
            raise ConnectionError("QMP connection closed")
        message = json.loads(line)
        if "event" not in message:
            return message


def pointer_sweep(stream, arguments):
    (x0, y0), (x1, y1) = arguments["from"], arguments["to"]
    width, height = arguments["screen"]
    steps = max(1, int(arguments["seconds"] * 120))
    for step in range(steps + 1):
        x = x0 + (x1 - x0) * step / steps
        y = y0 + (y1 - y0) * step / steps
        events = [
            {"type": "abs", "data": {"axis": "x", "value": int(x * 32767 / width)}},
            {"type": "abs", "data": {"axis": "y", "value": int(y * 32767 / height)}},
        ]
        stream.write(json.dumps({"execute": "input-send-event", "arguments": {"events": events}}) + "\n")
        stream.flush()
        reply = read_message(stream)
        if "error" in reply:
            sys.stderr.write("QMP error: %s\n" % json.dumps(reply["error"]))
            return 1
        time.sleep(1 / 120)
    return 0


def main(argv):
    if len(argv) not in (3, 4):
        sys.stderr.write(__doc__)
        return 2
    path, command = argv[1], argv[2]
    arguments = json.loads(argv[3]) if len(argv) == 4 else None

    with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as sock:
        sock.settimeout(30)
        sock.connect(path)
        stream = sock.makefile("rw", encoding="utf-8", newline="\n")

        greeting = read_message(stream)
        if "QMP" not in greeting:
            raise ConnectionError("unexpected QMP greeting: %r" % greeting)

        stream.write(json.dumps({"execute": "qmp_capabilities"}) + "\n")
        stream.flush()
        read_message(stream)

        if command == "pointer-sweep":
            return pointer_sweep(stream, arguments)

        request = {"execute": command}
        if arguments is not None:
            request["arguments"] = arguments
        stream.write(json.dumps(request) + "\n")
        stream.flush()
        reply = read_message(stream)

    if "error" in reply:
        sys.stderr.write("QMP error: %s\n" % json.dumps(reply["error"]))
        return 1
    print(json.dumps(reply.get("return", {})))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
