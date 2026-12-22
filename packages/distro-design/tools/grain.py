#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Writes assets/grain.png, the grain of the glass surfaces: 128 x 128
pixels of grey noise around the middle grey, that tiles, the same on every
run. The glass shader adds it to the surface, as much as the tokens say.

Usage: grain.py OUTPUT.png
"""
import random
import struct
import sys
import zlib

SIZE = 128


def chunk(kind, data):
    body = kind + data
    return struct.pack(">I", len(data)) + body + struct.pack(">I", zlib.crc32(body) & 0xFFFFFFFF)


def main():
    rng = random.Random(20261113)
    rows = bytearray()
    for _ in range(SIZE):
        rows.append(0)
        for _ in range(SIZE):
            rows.append(max(0, min(255, int(127.5 + rng.gauss(0, 1) * 52))))
    png = b"\x89PNG\r\n\x1a\n"
    png += chunk(b"IHDR", struct.pack(">IIBBBBB", SIZE, SIZE, 8, 0, 0, 0, 0))
    png += chunk(b"IDAT", zlib.compress(bytes(rows), 9))
    png += chunk(b"IEND", b"")
    with open(sys.argv[1], "wb") as out:
        out.write(png)


if __name__ == "__main__":
    main()
