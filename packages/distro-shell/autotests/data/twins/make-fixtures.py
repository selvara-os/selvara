#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Writes the small Windows program files the Twins tests read (ADR-0474).

Usage: make-fixtures.py [DIRECTORY]   (default: the directory of this file)

Every file is made here, byte by byte, from a few strings: no real Windows
program is ever downloaded or copied. Each one has a PE header, two sections
and, unless the case says otherwise, a version resource. The damaged ones
(truncated, loops, impossible sizes) check that the reader never crashes
or hangs. As a module, build_pe() makes one such file for other tests.
"""

import os
import struct
import sys

SECTION_ALIGN = 0x1000
FILE_ALIGN = 0x200
TEXT_RVA = 0x1000
RSRC_RVA = 0x3000  # a hole between the sections: the mapping must be used
E_LFANEW = 0x80


def utf16z(text):
    return text.encode("utf-16-le") + b"\0\0"


def pad4(data, base=0):
    return data + b"\0" * ((-(len(data) + base)) % 4)


def block(key, value=b"", children=b"", text=False, value_words=None, length=None):
    """One block of a version resource (wLength, wValueLength, wType, szKey)."""
    header_key = pad4(utf16z(key), 6)
    body = pad4(value) if children else value
    if value_words is None:
        value_words = len(value) // 2 if text else len(value)
    data = struct.pack("<HHH", 0, value_words, 1 if text else 0) + header_key + body + children
    total = len(data) if length is None else length
    return struct.pack("<H", total) + data[2:]


def version_blob(strings, translation="040904B0"):
    items = b""
    for name, value in strings.items():
        items += pad4(block(name, utf16z(value), text=True))
    table = block(translation, children=items, text=True)
    string_info = block("StringFileInfo", children=pad4(table), text=True)
    var = block("Translation", struct.pack("<HH", int(translation[:4], 16), int(translation[4:], 16)))
    var_info = block("VarFileInfo", children=pad4(var), text=True)
    fixed = struct.pack("<13I", 0xFEEF04BD, 0x10000, 0x10000, 0x10000, 0, 0, 0, 0x4, 0, 0, 0, 0, 0)
    return block("VS_VERSION_INFO", value=fixed, children=pad4(string_info) + var_info)


def directory(entries):
    """A resource directory: entries are (id, target) with target already encoded."""
    data = struct.pack("<IIHHHH", 0, 0, 0, 0, 0, len(entries))
    for entry_id, target in entries:
        data += struct.pack("<II", entry_id, target)
    return data


def resource_section(blobs, resource_type=16, loop=False, entry_count=None, size_override=None, rva_override=None):
    """The .rsrc section: root > type > name 1 > languages > data entries."""
    high = 0x80000000
    count = len(blobs)
    type_offset = 24
    lang_offset = 48
    entries_offset = lang_offset + 16 + 8 * count
    payload_offset = entries_offset + 16 * count
    root = directory([(resource_type, type_offset | high)])
    # loop: the type's only entry points back at the type directory itself.
    type_dir = directory([(1, (type_offset if loop else lang_offset) | high)])
    lang_dir = directory([(lang, entries_offset + 16 * i) for i, (lang, _) in enumerate(blobs)])
    entries = b""
    payload = b""
    for _, blob in blobs:
        rva = RSRC_RVA + payload_offset + len(payload) if rva_override is None else rva_override
        size = len(blob) if size_override is None else size_override
        entries += struct.pack("<IIII", rva, size, 0, 0)
        payload += pad4(blob)
    if entry_count is not None:
        # A directory that claims far more entries than the file holds.
        type_dir = type_dir[:14] + struct.pack("<H", entry_count) + type_dir[16:]
        root = root[:14] + struct.pack("<H", entry_count) + root[16:]
    return root + type_dir + lang_dir + entries + payload


def build_pe(blobs=None, bits=64, resource_type=16, with_resources=True, **resource_options):
    """A PE file whose version resource holds the given (language, blob) pairs."""
    blobs = blobs or []
    optional_magic = 0x20B if bits == 64 else 0x10B
    optional_size = 240 if bits == 64 else 224
    directories_at = 112 if bits == 64 else 96
    text = b"\xC3" + b"\0" * (FILE_ALIGN - 1)
    rsrc = resource_section(blobs, resource_type, **resource_options) if (blobs and with_resources) else b""
    rsrc_raw = rsrc + b"\0" * ((-len(rsrc)) % FILE_ALIGN)
    headers_size = FILE_ALIGN * 2
    text_raw_pointer = headers_size
    rsrc_raw_pointer = headers_size + len(text)
    sections = [
        (b".text\0\0\0", len(text), TEXT_RVA, len(text), text_raw_pointer, 0x60000020),
    ]
    if rsrc_raw:
        sections.append((b".rsrc\0\0\0", len(rsrc), RSRC_RVA, len(rsrc_raw), rsrc_raw_pointer, 0x40000040))
    optional = struct.pack("<H", optional_magic) + b"\0" * (directories_at - 2)
    directory_table = bytearray(16 * 8)
    if rsrc_raw:
        struct.pack_into("<II", directory_table, 2 * 8, RSRC_RVA, len(rsrc))
    optional = bytearray(optional)
    optional[directories_at - 4:directories_at] = struct.pack("<I", 16)
    optional += bytes(directory_table)
    assert len(optional) == optional_size, (len(optional), optional_size)
    coff = struct.pack("<HHIIIHH", 0x8664 if bits == 64 else 0x14C, len(sections), 0, 0, 0, optional_size, 0x0102)
    table = b"".join(struct.pack("<8sIIIIIIHHI", name, vsize, rva, rsize, rpointer, 0, 0, 0, 0, flags)
                     for name, vsize, rva, rsize, rpointer, flags in sections)
    dos = bytearray(E_LFANEW)
    dos[0:2] = b"MZ"
    struct.pack_into("<I", dos, 0x3C, E_LFANEW)
    header = bytes(dos) + b"PE\0\0" + coff + bytes(optional) + table
    header += b"\0" * (headers_size - len(header))
    return header + text + rsrc_raw


def strings_blob(product, company, description=None, language="040904B0", **extra):
    strings = {"CompanyName": company, "FileDescription": description or product, "ProductName": product}
    strings.update(extra)
    return version_blob(strings, language)


def fixtures():
    """The files, name to bytes."""
    english = 0x0409
    german = 0x0407
    files = {}
    files["firefox-64.exe"] = build_pe([(english, strings_blob("Firefox", "Mozilla Corporation", "Firefox Installer", LegalCopyright="Mozilla Foundation"))])
    files["vlc-32.exe"] = build_pe([(english, strings_blob("VLC media player", "VideoLAN", "VLC media player"))], bits=32)
    files["two-languages.exe"] = build_pe([
        (german, strings_blob("Produktname", "Firma GmbH", language="040704B0")),
        (english, strings_blob("English Name", "English Company")),
    ])
    files["unicode.exe"] = build_pe([(english, strings_blob("Café Über™ ® 日本", "Société"))])
    files["no-resources.exe"] = build_pe([], with_resources=False)
    files["other-resource.exe"] = build_pe([(english, strings_blob("Firefox", "Mozilla Corporation"))], resource_type=24)
    files["not-a-program.exe"] = b"This is a text file, not a Windows program.\n" * 20
    files["mz-only.exe"] = b"MZ" + b"\0" * 200
    good = files["firefox-64.exe"]
    files["truncated-headers.exe"] = good[:100]
    # Cut inside the version data (the file ends with zero padding).
    files["truncated-data.exe"] = good[:len(good.rstrip(b"\0")) - 10]
    files["bad-rva.exe"] = build_pe([(english, strings_blob("Firefox", "Mozilla Corporation"))], rva_override=0x7FFF0000)
    files["loop.exe"] = build_pe([(english, strings_blob("Firefox", "Mozilla Corporation"))], loop=True)
    files["huge-count.exe"] = build_pe([(english, strings_blob("Firefox", "Mozilla Corporation"))], entry_count=65535)
    files["huge-size.exe"] = build_pe([(english, strings_blob("Firefox", "Mozilla Corporation"))], size_override=0x7FFFFFFF)
    blob = strings_blob("Firefox", "Mozilla Corporation")
    files["short-length.exe"] = build_pe([(english, struct.pack("<H", 3) + blob[2:])])
    files["unterminated.exe"] = build_pe([(english, blob[:-6])])
    # The first block claims more bytes than the resource has.
    files["long-length.exe"] = build_pe([(english, struct.pack("<H", 0xFFF0) + blob[2:])])
    return files


def main():
    target = sys.argv[1] if len(sys.argv) > 1 else os.path.dirname(os.path.abspath(__file__))
    os.makedirs(target, exist_ok=True)
    for name, data in fixtures().items():
        with open(os.path.join(target, name), "wb") as out:
            out.write(data)


if __name__ == "__main__":
    main()
