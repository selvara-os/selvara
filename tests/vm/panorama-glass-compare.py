#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Compares every frame of a recording of the bar (tests/vm/glass-capture.py)
with the first one, taken before Panorama opened.

    panorama-glass-compare.py PREFIX [LIMIT]

PREFIX.raw, PREFIX.json and PREFIX.times are the recording. Pixels that
already change before Panorama opens (a clock, a meter) are left out. A
frame fails when more than LIMIT of the other pixels (default 0.03) differ
from the first by more than 16 levels in any channel. PREFIX-before.png and
PREFIX-worst.png show the first and the most different frame. Exit status 1
when a frame fails.
"""

import json
import struct
import sys
import zlib

THRESHOLD = 16
BASELINE_FRAMES = 20
# Every second pixel of every second row is compared: enough for a bar, and
# quick without any module outside the standard library.
STEP = 2
# QImage::Format_RGBX8888, RGBA8888 and RGBA8888_Premultiplied.
RGBA_FORMATS = (16, 17, 18)


def sample(data, width, height, stride):
    """The compared pixels of a frame: three channel lists, row by row."""
    channels = []
    for channel in range(3):
        channels.append(b"".join(data[y * stride + channel:y * stride + width * 4:4 * STEP]
                                 for y in range(0, height, STEP)))
    return channels


def changed(a, b):
    """The sampled pixels in which any channel differs by more than the threshold."""
    found = set()
    for first, second in zip(a, b):
        if first != second:
            found.update(i for i, (x, y) in enumerate(zip(first, second)) if abs(x - y) > THRESHOLD)
    return found


def grown(pixels, columns, count):
    return {j for i in pixels for dy in (-columns, 0, columns) for j in (i + dy - 1, i + dy, i + dy + 1)
            if 0 <= j < count}


def save_png(path, data, width, height, stride, rgba):
    rows = bytearray()
    for y in range(height):
        row = data[y * stride:y * stride + width * 4]
        rgb = bytearray(width * 3)
        for channel in range(3):
            rgb[channel::3] = row[(channel if rgba else 2 - channel)::4]
        rows += b"\x00" + rgb

    def chunk(kind, body):
        return struct.pack(">I", len(body)) + kind + body + struct.pack(">I", zlib.crc32(kind + body))

    with open(path, "wb") as handle:
        handle.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0))
                     + chunk(b"IDAT", zlib.compress(bytes(rows))) + chunk(b"IEND", b""))


def main(argv):
    if len(argv) not in (2, 3):
        sys.stderr.write(__doc__)
        return 2
    prefix = argv[1]
    limit = float(argv[2]) if len(argv) == 3 else 0.03
    with open(prefix + ".json") as handle:
        info = json.load(handle)
    with open(prefix + ".times") as handle:
        times = [float(line) for line in handle if line.strip()]
    width, height, stride = info["width"], info["height"], info["stride"]
    rgba = info["format"] in RGBA_FORMATS
    size = stride * height
    frames = []
    with open(prefix + ".raw", "rb") as handle:
        while len(data := handle.read(size)) == size:
            frames.append(data)
    if len(frames) <= BASELINE_FRAMES or len(frames) != len(times):
        print(f"not a usable recording: {len(frames)} frames, {len(times)} times")
        return 2
    columns = len(range(0, width, STEP))
    count = columns * len(range(0, height, STEP))
    first = sample(frames[0], width, height, stride)
    moving = set()
    for frame in frames[1:BASELINE_FRAMES]:
        if frame != frames[0]:
            moving |= changed(first, sample(frame, width, height, stride))
    moving = grown(moving, columns, count)
    compared = count - len(moving)
    if compared < count // 2:
        print("more than half of the bar changes before Panorama opens")
        return 2
    shares = []
    known = {frames[0]: 0.0}
    for frame in frames:
        if frame not in known:
            known[frame] = len(changed(first, sample(frame, width, height, stride)) - moving) / compared
        shares.append(known[frame])
    worst = max(range(len(shares)), key=shares.__getitem__)
    failed = [index for index, share in enumerate(shares) if share > limit]
    save_png(prefix + "-before.png", frames[0], width, height, stride, rgba)
    save_png(prefix + "-worst.png", frames[worst], width, height, stride, rgba)
    gaps = [b - a for a, b in zip(times, times[1:])]
    print(f"frames {len(frames)}, longest step {max(gaps) * 1000:.0f} ms, "
          f"worst frame {worst} at {times[worst] - times[0]:.2f} s: {shares[worst]:.2%} of the bar differs")
    if failed:
        print(f"{len(failed)} frames differ by more than {limit:.0%}, from {times[failed[0]] - times[0]:.2f} s "
              f"to {times[failed[-1]] - times[0]:.2f} s")
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
