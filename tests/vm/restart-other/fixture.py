#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Builds the disks of another system for the "Restart into Windows" test
(ADR-0483). Runs inside the build container with grub-efi-amd64-bin,
dosfstools, gdisk, mtools and e2fsprogs (tests/vm/test-restart-other.sh
installs them there).

Usage: fixture.py OUTDIR [DEBS_DIR]

Writes to OUTDIR:
  other-uefi.raw  a GPT disk with an EFI system partition holding the
                  dual-boot test's stand-ins (tests/vm/dualboot/fixture.py:
                  small GRUB images that print "DUALBOOT-STANDIN: <name>" on
                  the serial port): Windows Boot Manager at
                  EFI/Microsoft/Boot/bootmgfw.efi and OpenCore at
                  EFI/OC/OpenCore.efi, and a partition standing for Windows.
                  Nothing at the removable media path, so the firmware only
                  starts them through their own entries.
  other-bios.raw  an MBR disk whose first partition is what os-prober takes
                  for Windows 10 on a computer started with BIOS (FAT32 with
                  bootmgr and Boot/BCD, os-prober 1.83 20microsoft), with a
                  boot sector that prints "DUALBOOT-STANDIN: WINDOWS (BIOS)"
                  on the first serial port and stops: what GRUB's chainloader
                  +1 starts.
  files.img       (with DEBS_DIR) an ext4 image with the .deb files of
                  DEBS_DIR, the packages the test installs in the system.
  fixture.json    the SHA-256 of both disks of the other system.
"""

import hashlib
import json
import os
import subprocess
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "dualboot"))
import fixture as dualboot  # noqa: E402

SECTOR = 512
MIB = 1024 * 1024


def run(*command, **kwargs):
    subprocess.run(command, check=True, **kwargs)


def sha256(path):
    digest = hashlib.sha256()
    with open(path, "rb") as handle:
        for block in iter(lambda: handle.read(MIB), b""):
            digest.update(block)
    return digest.hexdigest()


def uefi_disk(outdir):
    disk = os.path.join(outdir, "other-uefi.raw")
    esp_dir = os.path.join(outdir, "esp")
    run("rm", "-rf", esp_dir, disk)
    windows = dualboot.standin(outdir, "standin-windows", "WINDOWS BOOT MANAGER")
    opencore = dualboot.standin(outdir, "standin-opencore", "OPENCORE")
    for relative, source in {"EFI/Microsoft/Boot/bootmgfw.efi": windows,
                             "EFI/OC/OpenCore.efi": opencore}.items():
        path = os.path.join(esp_dir, relative)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        run("cp", source, path)
    with open(os.path.join(esp_dir, "EFI/Microsoft/Boot/BCD"), "w") as handle:
        handle.write("stand-in file of the restart test\n")
    esp = os.path.join(outdir, "esp.img")
    run("rm", "-f", esp)
    run("mkfs.vfat", "-F", "32", "-n", "OTHER", "-C", esp, str(200 * 1024), stdout=subprocess.DEVNULL)
    for top in os.listdir(esp_dir):
        run("mcopy", "-s", "-i", esp, os.path.join(esp_dir, top), "::/")
    with open(disk, "wb") as handle:
        handle.truncate(300 * MIB)
    run("sgdisk", "-n", "1:2048:+200M", "-t", "1:EF00", "-c", "1:EFI System Partition",
        "-n", "2:0:0", "-t", "2:" + dualboot.BASIC_DATA_TYPE, "-c", "2:Windows",
        disk, stdout=subprocess.DEVNULL)
    run("dd", "if=" + esp, "of=" + disk, "bs=1M", "seek=1", "conv=notrunc,sparse", "status=none")
    os.remove(esp)
    return disk


# The boot sector of the BIOS stand-in, 16-bit code at 0x7C00 after the
# FAT32 BIOS parameter block (which ends at offset 0x5A):
#   cli; xor ax,ax; mov ds,ax; mov si,MESSAGE; mov dx,0x3F8
#   next: lodsb; test al,al; jz stop; out dx,al; jmp next
#   stop: hlt; jmp stop
CODE_OFFSET = 0x5A
BANNER = b"DUALBOOT-STANDIN: WINDOWS (BIOS)\r\n\0"


def boot_code():
    message = 0x7C00 + CODE_OFFSET + 22
    code = bytes([0xFA, 0x31, 0xC0, 0x8E, 0xD8, 0xBE, message & 0xFF, message >> 8, 0xBA, 0xF8, 0x03,
                  0xAC, 0x84, 0xC0, 0x74, 0x03, 0xEE, 0xEB, 0xF8,
                  0xF4, 0xEB, 0xFD])
    assert len(code) == 22
    return code + BANNER


def bios_disk(outdir):
    disk = os.path.join(outdir, "other-bios.raw")
    part = os.path.join(outdir, "windows.img")
    run("rm", "-f", disk, part)
    run("mkfs.vfat", "-F", "32", "-n", "WINDOWS", "-C", part, str(96 * 1024), stdout=subprocess.DEVNULL)
    bcd = os.path.join(outdir, "BCD")
    with open(bcd, "wb") as handle:
        # os-prober names the system after the UTF-16 text in BCD.
        handle.write("Windows 10".encode("utf-16-le") + b"\0\0")
    bootmgr = os.path.join(outdir, "bootmgr")
    with open(bootmgr, "w") as handle:
        handle.write("stand-in file of the restart test\n")
    run("mmd", "-i", part, "::/Boot")
    run("mcopy", "-i", part, bcd, "::/Boot/BCD")
    run("mcopy", "-i", part, bootmgr, "::/bootmgr")
    with open(part, "r+b") as handle:
        sector = bytearray(handle.read(SECTOR))
        sector[0:3] = bytes([0xEB, CODE_OFFSET - 2, 0x90])
        code = boot_code()
        sector[CODE_OFFSET:CODE_OFFSET + len(code)] = code
        assert sector[510:512] == b"\x55\xaa"
        handle.seek(0)
        handle.write(sector)
    with open(disk, "wb") as handle:
        handle.truncate(100 * MIB)
    run("sfdisk", "-q", disk, input=b"label: dos\nstart=2048, type=7, bootable\n")
    run("dd", "if=" + part, "of=" + disk, "bs=1M", "seek=1", "conv=notrunc", "status=none")
    for path in (part, bcd, bootmgr):
        os.remove(path)
    return disk


def files_image(outdir, debs):
    image = os.path.join(outdir, "files.img")
    run("rm", "-f", image)
    size = sum(os.path.getsize(os.path.join(debs, name)) for name in os.listdir(debs)) + 64 * MIB
    run("mkfs.ext4", "-q", "-L", "RESTARTFILES", "-d", debs, image, "%dk" % (size // 1024))


def main(argv):
    if len(argv) not in (2, 3):
        sys.stderr.write(__doc__)
        return 2
    outdir = argv[1]
    os.makedirs(outdir, exist_ok=True)
    sums = {}
    for disk in (uefi_disk(outdir), bios_disk(outdir)):
        sums[os.path.basename(disk)] = sha256(disk)
    if len(argv) == 3:
        files_image(outdir, argv[2])
    with open(os.path.join(outdir, "fixture.json"), "w") as handle:
        json.dump(sums, handle, indent=1)
    print("fixtures in %s" % outdir)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
