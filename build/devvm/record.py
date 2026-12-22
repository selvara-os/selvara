#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Records the dev VM's screen as the user sees it.

    record.py SOCKET OUT SECONDS

Takes QMP screendumps on SOCKET (the observer monitor, so input commands
keep their own) paced at 60 per second, until SECONDS have passed or
SIGINT. Writes OUT.mp4 (half size, 60 fps, real time), OUT.npy (quarter
size grey frames) and OUT.times (the host time of each frame, seconds).
Each dump goes through a file in /dev/shm: written to disk, 6 MB a frame
inside QEMU's main loop stalled the whole guest (ADR-0416)."""
import json
import os
import signal
import socket
import subprocess
import sys
import time

import numpy as np

RATE = 60


def main(argv):
    if len(argv) != 4:
        sys.stderr.write(__doc__)
        return 2
    sock_path, out, seconds = argv[1], argv[2], float(argv[3])
    stop = []
    signal.signal(signal.SIGINT, lambda *_: stop.append(True))
    sock = socket.socket(socket.AF_UNIX)
    sock.connect(sock_path)
    stream = sock.makefile("rw")

    def call(command, arguments=None):
        message = {"execute": command}
        if arguments:
            message["arguments"] = arguments
        stream.write(json.dumps(message) + "\n")
        stream.flush()
        while True:
            reply = json.loads(stream.readline())
            if "event" not in reply:
                return reply

    json.loads(stream.readline())
    call("qmp_capabilities")
    dump = "/dev/shm/devvm-record-%d.ppm" % os.getpid()
    encoder = None
    grey, times = [], []
    start = time.time()
    count = 0
    try:
        while not stop and time.time() - start < seconds:
            due = start + count / RATE
            now = time.time()
            if due > now:
                time.sleep(due - now)
            before = time.time()
            reply = call("screendump", {"filename": dump, "format": "ppm"})
            after = time.time()
            count += 1
            if "error" in reply:
                continue
            with open(dump, "rb") as handle:
                data = handle.read()
            # P6, width height, 255, then RGB.
            header = data.split(b"\n", 3)
            width, height = map(int, header[1].split())
            image = np.frombuffer(header[3], dtype=np.uint8)[: width * height * 3].reshape(height, width, 3)
            if encoder is None:
                encoder = subprocess.Popen(
                    ["ffmpeg", "-v", "error", "-y", "-f", "rawvideo", "-pix_fmt", "rgb24",
                     "-s", f"{width // 2}x{height // 2}", "-r", str(RATE), "-i", "-",
                     "-c:v", "libx264", "-preset", "veryfast", "-crf", "20", "-pix_fmt", "yuv420p", out + ".mp4"],
                    stdin=subprocess.PIPE)
            encoder.stdin.write(np.ascontiguousarray(image[::2, ::2]).tobytes())
            quarter = image[::4, ::4].astype(np.uint16)
            grey.append(((quarter[..., 0] * 77 + quarter[..., 1] * 150 + quarter[..., 2] * 29) >> 8).astype(np.uint8))
            # The screen as it was somewhere between request and reply.
            times.append((before + after) / 2)
    finally:
        if encoder is not None:
            encoder.stdin.close()
            encoder.wait()
        if os.path.exists(dump):
            os.unlink(dump)
    np.save(out + ".npy", np.array(grey))
    np.savetxt(out + ".times", np.array(times), fmt="%.6f")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
