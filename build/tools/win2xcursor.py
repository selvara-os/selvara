#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Convert a Windows cursor set (.cur and .ani) into an Xcursor theme.

Usage: win2xcursor.py THEME_DIR NAME COMMENT SOURCE_DIR

SOURCE_DIR holds the .cur and .ani files of one set. Each Windows file
carries several image sizes; for every role in ROLES they become one
Xcursor file with one nominal size per image size (up to MAX_NOMINAL), so
the desktop's cursor size setting picks the size. X cursor names that share a role become symlinks. Missing names
fall back to the inherited theme (Breeze). Needs Pillow for decoding the
embedded BMP and PNG images.
"""

import io
import os
import struct
import sys

from PIL import Image

# Windows file name -> X cursor names (first one is the real file).
ROLES = {
    "Normal.cur": ["default", "left_ptr", "arrow", "top_left_arrow", "left_arrow"],
    "Link.cur": ["pointer", "hand2", "hand1", "pointing_hand", "hand"],
    "Text.cur": ["text", "xterm", "ibeam"],
    "Busy.ani": ["wait", "watch"],
    "Working.ani": ["progress", "left_ptr_watch", "half-busy"],
    "Help.cur": ["help", "question_arrow", "whats_this", "left_ptr_help"],
    "Precision.cur": ["crosshair", "cross", "tcross", "cell"],
    "Unavailable.cur": ["not-allowed", "forbidden", "crossed_circle", "no-drop", "circle"],
    "Move.cur": ["move", "fleur", "all-scroll", "size_all"],
    "Alternate.cur": ["up-arrow", "center_ptr", "up_arrow"],
    "Handwriting.cur": ["pencil", "draft"],
    "Vertical Resize.cur": ["ns-resize", "size_ver", "sb_v_double_arrow", "v_double_arrow",
                            "n-resize", "s-resize", "row-resize", "top_side", "bottom_side"],
    "Horizontal Resize.cur": ["ew-resize", "size_hor", "sb_h_double_arrow", "h_double_arrow",
                              "e-resize", "w-resize", "col-resize", "left_side", "right_side"],
    "Diagonal Resize 1.cur": ["nwse-resize", "size_fdiag", "bd_double_arrow", "nw-resize",
                              "se-resize", "top_left_corner", "bottom_right_corner"],
    "Diagonal Resize 2.cur": ["nesw-resize", "size_bdiag", "fd_double_arrow", "ne-resize",
                              "sw-resize", "top_right_corner", "bottom_left_corner"],
    "Pan.cur": ["grab", "openhand"],
    "Closehand.cur": ["grabbing", "closedhand", "dnd-none"],
    "Zoom-in.cur": ["zoom-in"],
    "Zoom-out.cur": ["zoom-out"],
}

XCURSOR_IMAGE_TYPE = 0xFFFD0002
JIFFY_MS = 1000.0 / 60.0
# Larger images only add megabytes; desktops offer sizes up to 96-128.
MAX_NOMINAL = 128
# Every cursor provides these nominal sizes; animations that ship only one
# size are scaled down to them.
SIZES = (32, 48, 64, 96, 128)


def fill_sizes(images):
    """Add scaled copies for every size in SIZES that the images lack."""
    present = {entry[0] for entry in images}
    largest = max(present)
    frames = [entry for entry in images if entry[0] == largest]
    for size in SIZES:
        if size in present or size > largest:
            continue
        factor = size / largest
        for _nominal, image, xhot, yhot, delay in frames:
            scaled = image.resize((round(image.size[0] * factor), round(image.size[1] * factor)), Image.LANCZOS)
            images.append((size, scaled, round(xhot * factor), round(yhot * factor), delay))
    return images


def decode_dib(blob):
    """Decode the BMP (DIB) image of an icon entry: XOR colours plus AND mask."""
    header_size, width, height2, _planes, bpp, compression = struct.unpack_from("<IiiHHI", blob, 0)
    if compression not in (0, 3):
        raise ValueError("compressed DIB not supported")
    height = height2 // 2
    colors_used = struct.unpack_from("<I", blob, 32)[0]
    palette_count = colors_used or (1 << bpp if bpp <= 8 else 0)
    palette_offset = header_size + (12 if compression == 3 else 0)
    palette = [struct.unpack_from("<BBBB", blob, palette_offset + 4 * i) for i in range(palette_count)]
    pixels_offset = palette_offset + 4 * palette_count
    stride = ((width * bpp + 31) // 32) * 4
    mask_offset = pixels_offset + stride * height
    mask_stride = ((width + 31) // 32) * 4

    rgba = []
    has_alpha = False
    for row in range(height):
        src = pixels_offset + (height - 1 - row) * stride
        for x in range(width):
            if bpp == 32:
                b, g, r, a = struct.unpack_from("<BBBB", blob, src + 4 * x)
                has_alpha = has_alpha or a != 0
            elif bpp == 24:
                b, g, r = struct.unpack_from("<BBB", blob, src + 3 * x)
                a = 255
            else:
                bit = x * bpp
                value = (blob[src + bit // 8] >> (8 - bpp - bit % 8)) & ((1 << bpp) - 1)
                b, g, r, _ = palette[value]
                a = 255
            rgba.append([r, g, b, a])
    if not (bpp == 32 and has_alpha):
        # No alpha channel: transparency comes from the AND mask.
        for row in range(height):
            src = mask_offset + (height - 1 - row) * mask_stride
            for x in range(width):
                if (blob[src + x // 8] >> (7 - x % 8)) & 1:
                    rgba[row * width + x][3] = 0
    image = Image.new("RGBA", (width, height))
    image.putdata([tuple(p) for p in rgba])
    return image


def decode_icon(data):
    """Return [(image RGBA, xhot, yhot)] for every entry of a CUR/ICO file."""
    _reserved, _kind, count = struct.unpack_from("<HHH", data, 0)
    frames = []
    for i in range(count):
        _w, _h, _colors, _r, xhot, yhot, size, offset = struct.unpack_from("<BBBBHHII", data, 6 + 16 * i)
        blob = data[offset:offset + size]
        if blob.startswith(b"\x89PNG"):
            image = Image.open(io.BytesIO(blob)).convert("RGBA")
        else:
            image = decode_dib(blob)
        frames.append((image, xhot, yhot))
    return frames


def decode_ani(data):
    """Return [(image, xhot, yhot, delay_ms)] for each step of an ANI file,
    one entry per image size of each step."""
    if data[0:4] != b"RIFF" or data[8:12] != b"ACON":
        raise ValueError("not an ANI file")
    pos = 12
    header = None
    rates = None
    sequence = None
    icons = []
    while pos + 8 <= len(data):
        chunk, size = data[pos:pos + 4], struct.unpack_from("<I", data, pos + 4)[0]
        body = data[pos + 8:pos + 8 + size]
        if chunk == b"anih":
            header = struct.unpack_from("<9I", body, 0)
        elif chunk == b"rate":
            rates = list(struct.unpack_from("<%dI" % (size // 4), body, 0))
        elif chunk == b"seq ":
            sequence = list(struct.unpack_from("<%dI" % (size // 4), body, 0))
        elif chunk == b"LIST" and body[0:4] == b"fram":
            inner = 4
            while inner + 8 <= len(body):
                sub, subsize = body[inner:inner + 4], struct.unpack_from("<I", body, inner + 4)[0]
                if sub == b"icon":
                    icons.append(decode_icon(body[inner + 8:inner + 8 + subsize]))
                inner += 8 + subsize + (subsize & 1)
        pos += 8 + size + (size & 1)
    steps = header[2] if header else len(icons)
    default_rate = header[7] if header else 6
    frames = []
    for step in range(steps):
        frame = sequence[step] if sequence else step
        jiffies = rates[step] if rates else default_rate
        for image, xhot, yhot in icons[frame]:
            frames.append((image, xhot, yhot, max(1, round(jiffies * JIFFY_MS))))
    return frames


def premultiplied_argb(image):
    raw = image.tobytes()
    out = bytearray()
    for i in range(0, len(raw), 4):
        r, g, b, a = raw[i], raw[i + 1], raw[i + 2], raw[i + 3]
        out += struct.pack("<I", (a << 24) | ((r * a // 255) << 16) | ((g * a // 255) << 8) | (b * a // 255))
    return bytes(out)


def write_xcursor(path, images):
    """images: [(nominal, image, xhot, yhot, delay_ms)], sorted by nominal size."""
    header_size = 16
    toc_size = 12 * len(images)
    chunks = []
    position = header_size + toc_size
    toc = b""
    for nominal, image, xhot, yhot, delay in images:
        width, height = image.size
        chunk = struct.pack("<9I", 36, XCURSOR_IMAGE_TYPE, nominal, 1, width, height,
                            min(xhot, width - 1), min(yhot, height - 1), delay)
        chunk += premultiplied_argb(image)
        toc += struct.pack("<3I", XCURSOR_IMAGE_TYPE, nominal, position)
        position += len(chunk)
        chunks.append(chunk)
    with open(path, "wb") as handle:
        handle.write(b"Xcur" + struct.pack("<3I", header_size, 0x10000, len(images)))
        handle.write(toc)
        for chunk in chunks:
            handle.write(chunk)


def main(argv):
    if len(argv) != 5:
        sys.stderr.write(__doc__)
        return 2
    theme_dir, name, comment, source = argv[1:5]
    cursors_dir = os.path.join(theme_dir, "cursors")
    os.makedirs(cursors_dir, exist_ok=True)
    sizes = set()
    for filename, names in ROLES.items():
        images = []
        with open(os.path.join(source, filename), "rb") as handle:
            data = handle.read()
        if filename.endswith(".ani"):
            for image, xhot, yhot, delay in decode_ani(data):
                images.append((image.size[0], image, xhot, yhot, delay))
        else:
            for image, xhot, yhot in decode_icon(data):
                images.append((image.size[0], image, xhot, yhot, 0))
        images = fill_sizes([entry for entry in images if entry[0] <= MAX_NOMINAL])
        # Stable sort: animation frames of one size keep their order.
        images.sort(key=lambda entry: entry[0])
        sizes.update(entry[0] for entry in images)
        write_xcursor(os.path.join(cursors_dir, names[0]), images)
        for alias in names[1:]:
            link = os.path.join(cursors_dir, alias)
            if os.path.lexists(link):
                os.remove(link)
            os.symlink(names[0], link)
    with open(os.path.join(theme_dir, "index.theme"), "w", encoding="utf-8") as handle:
        handle.write("[Icon Theme]\nName=%s\nComment=%s\nInherits=breeze_cursors\n" % (name, comment))
    print("%s: sizes %s" % (theme_dir, sorted(sizes)))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
