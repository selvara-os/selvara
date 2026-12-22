#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Add nominal sizes to the Xcursor files of a cursor theme.

Usage: cursor-sizes.py SOURCE_THEME_DIR OUTPUT_THEME_DIR SIZE...

Copies the theme (index.theme, cursor.theme, symbolic links) and writes
every cursor file with images at the extra nominal SIZEs, scaled down
from the nearest larger size the file already has, frame by frame for
animated cursors, with the hotspot scaled the same way. The default
pointer size is 40 px (ADR-0215), which the masters (32, 48, 64, 96 and
128 px) do not have: without an image at that size KWin would scale one
at run time on every change of shape.
"""

import shutil
import struct
import sys
from pathlib import Path

from PIL import Image

IMAGE_TYPE = 0xFFFD0002
IMAGE_HEADER = 36


def read_chunks(data: bytes):
    magic, header, _version, count = struct.unpack_from("<4sIII", data, 0)
    if magic != b"Xcur":
        raise ValueError("not an Xcursor file")
    chunks = []
    for index in range(count):
        kind, subtype, position = struct.unpack_from("<III", data, header + index * 12)
        if kind == IMAGE_TYPE:
            _size, _kind, _subtype, _version, width, height, xhot, yhot, delay = struct.unpack_from("<IIIIIIIII", data, position)
            start = position + IMAGE_HEADER
            pixels = data[start:start + width * height * 4]
            chunks.append({"type": kind, "subtype": subtype, "width": width, "height": height,
                           "xhot": xhot, "yhot": yhot, "delay": delay, "pixels": pixels})
        else:
            # Comments: kept as they are.
            length = struct.unpack_from("<I", data, position)[0]
            chunk_size = length + struct.unpack_from("<I", data, position + 16)[0]
            chunks.append({"type": kind, "subtype": subtype, "raw": data[position:position + chunk_size]})
    return chunks


def scaled(chunk, size: int):
    factor = size / chunk["subtype"]
    width = max(1, round(chunk["width"] * factor))
    height = max(1, round(chunk["height"] * factor))
    # Xcursor pixels are premultiplied ARGB in little-endian words.
    image = Image.frombytes("RGBa", (chunk["width"], chunk["height"]), chunk["pixels"], "raw", "BGRa")
    image = image.resize((width, height), Image.LANCZOS)
    return {"type": IMAGE_TYPE, "subtype": size, "width": width, "height": height,
            "xhot": min(width - 1, round(chunk["xhot"] * factor)),
            "yhot": min(height - 1, round(chunk["yhot"] * factor)),
            "delay": chunk["delay"], "pixels": image.tobytes("raw", "BGRa")}


def write_chunks(chunks) -> bytes:
    header = 16
    toc = header + 12 * len(chunks)
    bodies = []
    entries = []
    position = toc
    for chunk in chunks:
        if chunk["type"] == IMAGE_TYPE:
            body = struct.pack("<IIIIIIIII", IMAGE_HEADER, IMAGE_TYPE, chunk["subtype"], 1, chunk["width"],
                               chunk["height"], chunk["xhot"], chunk["yhot"], chunk["delay"]) + chunk["pixels"]
        else:
            body = chunk["raw"]
        entries.append(struct.pack("<III", chunk["type"], chunk["subtype"], position))
        bodies.append(body)
        position += len(body)
    return struct.pack("<4sIII", b"Xcur", header, 0x10000, len(chunks)) + b"".join(entries) + b"".join(bodies)


def add_sizes(data: bytes, sizes) -> bytes:
    chunks = read_chunks(data)
    images = [chunk for chunk in chunks if chunk["type"] == IMAGE_TYPE]
    nominal = sorted({chunk["subtype"] for chunk in images})
    for size in sizes:
        if size in nominal:
            continue
        larger = [value for value in nominal if value > size]
        source = larger[0] if larger else nominal[-1]
        chunks.extend(scaled(chunk, size) for chunk in images if chunk["subtype"] == source)
    chunks.sort(key=lambda chunk: (chunk["type"] != IMAGE_TYPE, chunk["subtype"]))
    return write_chunks(chunks)


def main(argv) -> int:
    if len(argv) < 4:
        sys.stderr.write(__doc__)
        return 2
    source, output = Path(argv[1]), Path(argv[2])
    sizes = [int(value) for value in argv[3:]]
    if output.exists():
        shutil.rmtree(output)
    shutil.copytree(source, output, symlinks=True)
    for path in sorted((output / "cursors").iterdir()):
        if path.is_symlink() or not path.is_file():
            continue
        path.write_bytes(add_sizes(path.read_bytes(), sizes))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
