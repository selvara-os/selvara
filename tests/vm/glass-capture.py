#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Records an area of the screen inside the guest session through KWin's
ScreenShot2 interface, for frame-by-frame checks of glass and flicker on
virgl, where QEMU's screendump has no surface to read.

    glass-capture.py OUT SECONDS X Y WIDTH HEIGHT

Calls CaptureArea as fast as KWin answers for SECONDS and writes OUT.raw
(the frames one after the other, as KWin gives them), OUT.times (the
guest's monotonic time of each frame, seconds) and OUT.json (width,
height, stride, format of a frame). Each capture is drawn by KWin with its
effects, the way the screen shows it.

The interpreter must be allowed to call ScreenShot2: a desktop file whose
Exec is the interpreter's real path and that lists
X-KDE-DBUS-Restricted-Interfaces=org.kde.KWin.ScreenShot2, installed in the
test VM only (tests/vm/test-glass-motion.sh does it).
"""

import json
import os
import sys
import time

import dbus


def capture(iface, x, y, width, height):
    read_end, write_end = os.pipe()
    meta = iface.CaptureArea(x, y, width, height, {"native-resolution": True}, dbus.types.UnixFd(write_end))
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


def main(argv):
    if len(argv) != 7:
        sys.stderr.write(__doc__)
        return 2
    out, seconds = argv[1], float(argv[2])
    x, y, width, height = (int(v) for v in argv[3:7])
    bus = dbus.SessionBus()
    iface = dbus.Interface(bus.get_object("org.kde.KWin", "/org/kde/KWin/ScreenShot2"), "org.kde.KWin.ScreenShot2")
    meta, frame = capture(iface, x, y, width, height)
    info = {key: int(meta[key]) for key in ("width", "height", "stride", "format")}
    with open(out + ".json", "w") as handle:
        json.dump(info, handle)
    end = time.monotonic() + seconds
    count = 0
    with open(out + ".raw", "wb") as frames, open(out + ".times", "w") as times:
        print("recording", flush=True)
        while time.monotonic() < end:
            stamp = time.monotonic()
            _, frame = capture(iface, x, y, width, height)
            frames.write(frame)
            times.write(f"{stamp:.6f}\n")
            count += 1
    print(f"frames {count}", flush=True)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
