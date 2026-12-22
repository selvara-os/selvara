#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Builds the disk of a dual-boot install test (ADR-0324). Runs inside the
build container with grub-efi-amd64-bin, dosfstools, gdisk and mtools
(tests/vm/test-dualboot.sh installs them there).

Usage: fixture.py CASE OUTDIR

CASE is one of
  opencore-entry     OpenCore on the EFI system partition, with its
                     bootstrap at the removable media path
                     (EFI/BOOT/BOOTx64.efi); the test gives it a boot entry
  opencore-removable the same, started by the firmware from the removable
                     media path only (no boot entry of its own)
  windows            Windows Boot Manager, with its copy at the removable
                     media path; the test gives it a boot entry
  none               an empty disk

The stand-in boot managers are small GRUB images that print who they are on
the screen and on the serial port ("DUALBOOT-STANDIN: <name>") and show a
menu with a second entry that starts @DISTRO_ID@, as OpenCore's picker or
Windows' boot menu would. The disk is GPT: a 200 MiB EFI system partition,
a 4 GiB partition with an APFS container header standing for macOS (OpenCore
cases) or an NTFS-typed one for Windows, and free space for the
installation. Writes OUTDIR/disk.raw and OUTDIR/fixture.json (case, the EFI
system partition's offset, the SHA-256 of every file the other system put
there).
"""

import hashlib
import json
import os
import struct
import subprocess
import sys
import uuid

DISTRO_ID = os.environ["DISTRO_ID"]
DISK_SIZE = 40 * 1024 ** 3
SECTOR = 512
ESP_START = 2048
ESP_SECTORS = 200 * 2048
OTHER_SECTORS = 4 * 1024 * 2048
DISK_GUID = "0c0ffee0-1234-4abc-8def-0123456789ab"
ESP_GUID = "5ad1e7c0-0b1d-4e5f-9a3c-0e5f1d2c3b4a"
OTHER_GUID = "7e3a9b51-2c4d-4f60-8a1b-9c0d1e2f3a4b"
APFS_TYPE = "7C3457EF-0000-11AA-AA11-00306543ECAC"
BASIC_DATA_TYPE = "EBD0A0A2-B9E5-4433-87C0-68B6B72699C7"
CASES = ("opencore-entry", "opencore-removable", "windows", "none")


def run(*command, **kwargs):
    subprocess.run(command, check=True, **kwargs)


def standin(outdir, name, banner):
    """A GRUB image that shows BANNER on the screen and the serial port and
    waits in a menu whose second entry starts @DISTRO_ID@."""
    cfg = os.path.join(outdir, name + ".cfg")
    with open(cfg, "w") as handle:
        handle.write("""serial --unit=0 --speed=115200
terminal_input console serial
terminal_output console serial
set timeout=-1
echo "DUALBOOT-STANDIN: %(banner)s"
menuentry "%(banner)s" {
	echo "DUALBOOT-STANDIN: %(banner)s, chosen"
	sleep 3600
}
menuentry "Start %(id)s" {
	echo "DUALBOOT-STANDIN: starting %(id)s"
	insmod part_gpt
	insmod fat
	insmod chain
	search --no-floppy --file --set=root /EFI/%(id)s/shimx64.efi
	chainloader /EFI/%(id)s/shimx64.efi
	boot
}
""" % {"banner": banner, "id": DISTRO_ID})
    image = os.path.join(outdir, name + ".efi")
    run("grub-mkstandalone", "-O", "x86_64-efi", "-o", image,
        # Every module in the image: searching the disks loads the file
        # system modules (and their helpers) on demand.
        "--locales=", "--themes=", "--fonts=",
        "boot/grub/grub.cfg=" + cfg)
    return image


def apfs_header():
    """The first block of an APFS container: enough for blkid to report
    the partition as apfs (libblkid superblocks/apfs.c)."""
    block = bytearray(4096)
    struct.pack_into("<QQQHHHH", block, 0, 0, 1, 1, 1, 0x8000, 0, 0)
    block[32:36] = b"NXSB"
    struct.pack_into("<IQ", block, 36, 4096, OTHER_SECTORS * SECTOR // 4096)
    block[72:88] = uuid.UUID(OTHER_GUID).bytes
    # Fletcher-64 over everything after the checksum field (APFS reference,
    # "Object checksum").
    low = high = 0
    for (word,) in struct.iter_unpack("<I", bytes(block[8:])):
        low = (low + word) % 0xFFFFFFFF
        high = (high + low) % 0xFFFFFFFF
    check_low = 0xFFFFFFFF - ((low + high) % 0xFFFFFFFF)
    check_high = 0xFFFFFFFF - ((low + check_low) % 0xFFFFFFFF)
    struct.pack_into("<II", block, 0, check_low, check_high)
    return bytes(block)


def sha256(path):
    with open(path, "rb") as handle:
        return hashlib.sha256(handle.read()).hexdigest()


def main(argv):
    if len(argv) != 3 or argv[1] not in CASES:
        sys.stderr.write(__doc__)
        return 2
    case, outdir = argv[1], argv[2]
    os.makedirs(outdir, exist_ok=True)
    disk = os.path.join(outdir, "disk.raw")
    run("rm", "-f", disk)
    with open(disk, "wb") as handle:
        handle.truncate(DISK_SIZE)
    files = {}
    if case == "none":
        with open(os.path.join(outdir, "fixture.json"), "w") as handle:
            json.dump({"case": case, "files": files}, handle, indent=1)
        print("fixture %s in %s" % (case, outdir))
        return 0

    esp_dir = os.path.join(outdir, "esp")
    run("rm", "-rf", esp_dir)
    if case.startswith("opencore"):
        bootstrap = standin(outdir, "standin-bootstrap", "OPENCORE BOOTSTRAP")
        opencore = standin(outdir, "standin-opencore", "OPENCORE")
        layout = {"EFI/BOOT/BOOTx64.efi": bootstrap, "EFI/OC/OpenCore.efi": opencore}
        for extra in ("EFI/OC/config.plist", "EFI/OC/Drivers/OpenRuntime.efi",
                      "EFI/OC/Kexts/Lilu.kext/Contents/Info.plist", "EFI/OC/ACPI/SSDT-PLUG.aml"):
            layout[extra] = None
    else:
        windows = standin(outdir, "standin-windows", "WINDOWS BOOT MANAGER")
        layout = {"EFI/Microsoft/Boot/bootmgfw.efi": windows, "EFI/BOOT/BOOTX64.EFI": windows,
                  "EFI/Microsoft/Boot/BCD": None}
    for relative, source in layout.items():
        path = os.path.join(esp_dir, relative)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        if source:
            run("cp", source, path)
        else:
            with open(path, "w") as handle:
                handle.write("stand-in file of the dual-boot test\n")
        files[relative] = sha256(path)

    esp = os.path.join(outdir, "esp.img")
    run("rm", "-f", esp)
    run("mkfs.vfat", "-F", "32", "-n", "EFI", "-C", esp, str(ESP_SECTORS * SECTOR // 1024),
        stdout=subprocess.DEVNULL)
    for top in os.listdir(esp_dir):
        run("mcopy", "-s", "-i", esp, os.path.join(esp_dir, top), "::/")

    other_start = ESP_START + ESP_SECTORS
    other = (APFS_TYPE, "Macintosh HD") if case.startswith("opencore") else (BASIC_DATA_TYPE, "Windows")
    run("sgdisk", "-U", DISK_GUID,
        "-n", "1:%d:%d" % (ESP_START, ESP_START + ESP_SECTORS - 1), "-t", "1:EF00",
        "-u", "1:" + ESP_GUID, "-c", "1:EFI System Partition",
        "-n", "2:%d:%d" % (other_start, other_start + OTHER_SECTORS - 1), "-t", "2:" + other[0],
        "-u", "2:" + OTHER_GUID, "-c", "2:" + other[1],
        disk, stdout=subprocess.DEVNULL)
    run("dd", "if=" + esp, "of=" + disk, "bs=1M", "seek=%d" % (ESP_START * SECTOR // 2 ** 20),
        "conv=notrunc,sparse", "status=none")
    if case.startswith("opencore"):
        with open(disk, "r+b") as handle:
            handle.seek(other_start * SECTOR)
            handle.write(apfs_header())

    with open(os.path.join(outdir, "fixture.json"), "w") as handle:
        json.dump({"case": case, "esp_offset": ESP_START * SECTOR, "files": files}, handle, indent=1)
    print("fixture %s in %s" % (case, outdir))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
