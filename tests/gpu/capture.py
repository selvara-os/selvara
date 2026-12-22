#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Records the test session's screen through KWin's ScreenShot2 interface.

Usage: capture.py FILE SECONDS OUTPUT [FPS]

KWin's PipeWire stream of an output delivers a frame only when the nested
compositor reports one as presented, and in the nested session that stops
after the first frames; ScreenShot2 draws the screen fresh on every call
(about 80 a second on the RTX 3050). The captures are laid on a constant
grid of FPS frames a second (60 by default, the rate the nested session
draws at): each grid frame is the newest capture, repeated when the session
drew nothing new. Encoded by the graphics card (nvh264enc) into an MP4.

The interpreter must be allowed to call ScreenShot2: gpu-session.sh setup
installs a desktop file for it in the test image only.
"""

import os
import subprocess
import sys
import time

import dbus


def capture(iface, output):
    read_end, write_end = os.pipe()
    meta = iface.CaptureScreen(output, {"native-resolution": True}, dbus.types.UnixFd(write_end))
    os.close(write_end)
    size = int(meta["stride"]) * int(meta["height"])
    data = bytearray()
    while len(data) < size:
        chunk = os.read(read_end, min(1 << 22, size - len(data)))
        if not chunk:
            break
        data += chunk
    os.close(read_end)
    return meta, bytes(data)


def main():
    path, seconds, output = sys.argv[1], float(sys.argv[2]), sys.argv[3]
    fps = int(sys.argv[4]) if len(sys.argv) > 4 else 60
    bus = dbus.SessionBus()
    iface = dbus.Interface(bus.get_object("org.kde.KWin", "/org/kde/KWin/ScreenShot2"), "org.kde.KWin.ScreenShot2")

    try:
        meta, frame = capture(iface, output)
    except dbus.exceptions.DBusException as error:
        # KWin finds the desktop file that allows the interpreter through
        # the application cache, which an installed package can leave
        # stale: build it again and retry once.
        if "NoAuthorized" not in str(error):
            raise
        subprocess.run(["kbuildsycoca6", "--noincremental"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=False)
        time.sleep(1)
        meta, frame = capture(iface, output)
    width, height, stride = int(meta["width"]), int(meta["height"]), int(meta["stride"])
    if stride != width * 4:
        sys.exit(f"unexpected stride {stride} for width {width}")
    encoder = subprocess.Popen([
        "gst-launch-1.0", "-q", "-e", "fdsrc", "fd=0", "blocksize=" + str(stride * height),
        "!", "rawvideoparse", f"width={width}", f"height={height}", "format=bgrx", f"framerate={fps}/1",
        "!", "queue", "max-size-buffers=16",
        "!", "nvh264enc", "preset=p4", "rc-mode=constqp", "qp-const-i=16", "qp-const-p=18", "bframes=0",
        "!", "h264parse", "!", "mp4mux", "!", "filesink", f"location={path}",
    ], stdin=subprocess.PIPE)

    # For whoever plays something for the recording: frames are flowing.
    open(path + ".started", "w").close()
    start = time.monotonic()
    total = int(seconds * fps)
    written = 0
    while written < total:
        due = min(total, int((time.monotonic() - start) * fps) + 1)
        while written < due:
            encoder.stdin.write(frame)
            written += 1
        if written < total:
            _, frame = capture(iface, output)
    encoder.stdin.close()
    encoder.wait()


if __name__ == "__main__":
    main()
