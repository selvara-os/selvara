#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Builds the disks of the Disk page tests (ADR-0421). Runs inside the
build container, privileged (FUSE for ntfs-3g), with ntfs-3g, fuse3,
e2fsprogs, fdisk, dosfstools, mtools and grub-efi-amd64-bin installed
(tests/vm/test-disk.sh installs them there).

Usage: fixture.py FIXTURE OUTDIR

FIXTURE is one of
  mbr    MBR disk, 64 GiB: a 32 GiB NTFS part standing for Windows (bootmgr
         and Boot/BCD as os-prober looks for them on BIOS, active), a 6 GiB
         ext4 part standing for another Linux (os-release, a dynamic
         loader, /boot), then free space
  gpt    GPT disk, 64 GiB: a 260 MiB EFI system partition with the
         dual-boot test's stand-in Windows Boot Manager, a 16 MiB Microsoft
         reserved part, an 8 GiB NTFS part (Windows), a 30 GiB ext4 part
         (another Linux), then free space
  multi  two disks: the first (32 GiB, GPT) holds an ext4 and an NTFS part
         with files and no system; the second (40 GiB) is empty
  empty  one empty 40 GiB disk

Every file system holds known files, among them pseudo-random data of
several sizes (fixture.blob, reproducible from the seed and size recorded
for each); their SHA-256 go into OUTDIR/fixture.json with the
disks (file, model, size, partition table) and each partition's place,
type, identifiers and role. The disks are sparse files OUTDIR/disk<N>.raw.
"""

import hashlib
import importlib.util
import json
import os
import random
import shutil
import subprocess
import sys

SECTOR = 512
MIB = 1024 ** 2
GIB = 1024 ** 3
HERE = os.path.dirname(os.path.abspath(__file__))
FIXTURES = ("mbr", "gpt", "multi", "empty")
# Models as SATA disks report them (QEMU ide-hd model=).
MODELS = {"mbr": ["WDC WD5000LPVX-22V0TT0"], "gpt": ["Samsung SSD 860 EVO 500GB"],
          "multi": ["KINGSTON SA400S37240G", "Samsung SSD 870 EVO 500GB"],
          "empty": ["Crucial CT500MX500SSD1"]}
ESP_TYPE = "C12A7328-F81F-11D2-BA4B-00A0C93EC93B"
MSR_TYPE = "E3C9E316-0B5C-4DB8-817D-F92DF00215AE"
BASIC_DATA_TYPE = "EBD0A0A2-B9E5-4433-87C0-68B6B72699C7"
LINUX_TYPE = "0FC63DAF-8483-4772-8E79-3D69D8477DE4"
OS_RELEASE = 'NAME="Stand-in Linux"\nPRETTY_NAME="Stand-in Linux 1.0"\nID=standin\nVERSION_ID="1.0"\n'


def run(*command, **kwargs):
    subprocess.run(command, check=True, **kwargs)


def sha256(path):
    digest = hashlib.sha256()
    with open(path, "rb") as handle:
        for block in iter(lambda: handle.read(MIB), b""):
            digest.update(block)
    return digest.hexdigest()


def blob(path, size, seed):
    """SIZE bytes of reproducible pseudo-random data."""
    generator = random.Random(seed)
    with open(path, "wb") as handle:
        left = size
        while left > 0:
            chunk = min(left, MIB)
            handle.write(generator.randbytes(chunk))
            left -= chunk


def tree(root, kind, seed):
    """Known files for a file system of KIND (windows, linux, data)."""
    shutil.rmtree(root, ignore_errors=True)
    files = {}
    blobs = {}

    def add(relative, data=None, size=0):
        path = os.path.join(root, relative)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        if data is not None:
            with open(path, "wb") as handle:
                handle.write(data)
        else:
            blob(path, size, "%s-%s" % (seed, relative))
            blobs[relative] = size
        files[relative] = sha256(path)

    if kind == "windows":
        add("bootmgr", b"stand-in boot manager of the disk test\n")
        # os-prober (mounted/20microsoft) names the version it finds in the
        # BCD store, written in UTF-16.
        add("Boot/BCD", "BCD stand-in: Windows 10".encode("utf-16-le"))
        add("Windows/System32/config/SOFTWARE", size=3 * MIB)
        add("Users/Tester/Documents/report.txt", "Quarterly report, draft 3\r\n".encode() * 200)
        add("Users/Tester/Pictures/holiday.raw", size=48 * MIB)
    elif kind == "linux":
        add("etc/os-release", OS_RELEASE.encode())
        # os-prober (mounted/90linux-distro) needs a dynamic loader; GRUB's
        # FUSE mount does not follow links, so it is a plain file.
        add("usr/lib64/ld-linux-x86-64.so.2", b"stand-in dynamic loader\n")
        add("boot/README", b"stand-in /boot\n")
        add("home/tester/notes.txt", b"Shopping: bread, milk, coffee\n" * 100)
        add("home/tester/archive.tar", size=40 * MIB)
        add("var/lib/standin/state.db", size=6 * MIB)
    else:
        add("Photos/2025/beach.jpg", size=12 * MIB)
        add("Music/song.flac", size=24 * MIB)
        add("Documents/letter.txt", b"Dear reader,\nthis file must survive.\n" * 50)
    return files, blobs


def make_ntfs(image, size, label, root):
    run("truncate", "-s", str(size), image)
    run("mkntfs", "-q", "-F", "-Q", "-L", label, image, stderr=subprocess.DEVNULL)
    mount = image + ".mnt"
    os.makedirs(mount, exist_ok=True)
    run("ntfs-3g", image, mount)
    try:
        for top in sorted(os.listdir(root)):
            run("cp", "-r", os.path.join(root, top), mount + "/")
    finally:
        run("umount", mount)
    os.rmdir(mount)
    return {"fs": "ntfs", "label": label}


def make_ext4(image, size, label, root):
    run("truncate", "-s", str(size), image)
    run("mkfs.ext4", "-q", "-F", "-L", label, "-E", "lazy_itable_init=0,lazy_journal_init=0",
        "-d", root, image)
    return {"fs": "ext4", "label": label}


def make_esp(image, size, outdir):
    """The dual-boot test's stand-in Windows Boot Manager on a FAT32 EFI
    system partition (tests/vm/dualboot/fixture.py)."""
    spec = importlib.util.spec_from_file_location(
        "dualboot_fixture", os.path.join(HERE, "..", "dualboot", "fixture.py"))
    dualboot = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(dualboot)
    windows = dualboot.standin(outdir, "standin-windows", "WINDOWS BOOT MANAGER")
    root = os.path.join(outdir, "esp")
    shutil.rmtree(root, ignore_errors=True)
    files = {}
    for relative, source in (("EFI/Microsoft/Boot/bootmgfw.efi", windows),
                             ("EFI/BOOT/BOOTX64.EFI", windows),
                             ("EFI/Microsoft/Boot/BCD", None)):
        path = os.path.join(root, relative)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        if source:
            shutil.copy(source, path)
        else:
            with open(path, "wb") as handle:
                handle.write("BCD stand-in: Windows 10".encode("utf-16-le"))
        files[relative] = sha256(path)
    run("mkfs.vfat", "-F", "32", "-n", "SYSTEM", "-i", "5ad1e7c0", "-C", image,
        str(size // 1024), stdout=subprocess.DEVNULL)
    for top in os.listdir(root):
        run("mcopy", "-s", "-i", image, os.path.join(root, top), "::/")
    return {"fs": "vfat", "label": "SYSTEM", "volume_id": "5AD1E7C0"}, files


def sfdisk(disk, label, parts, disk_id):
    """Writes the partition table: PARTS are dicts with start, sectors,
    type and (GPT) uuid and name."""
    lines = ["label: %s" % label, "label-id: %s" % disk_id, "unit: sectors", ""]
    for part in parts:
        fields = ["start=%d" % part["start"], "size=%d" % part["sectors"], "type=%s" % part["type"]]
        if label == "gpt":
            fields += ["uuid=%s" % part["uuid"], 'name="%s"' % part["name"]]
        if part.get("bootable"):
            fields.append("bootable")
        lines.append(", ".join(fields))
    run("sfdisk", "--quiet", "--no-reread", "--no-tell-kernel", disk,
        input="\n".join(lines) + "\n", text=True)


def place(disk, image, start):
    run("dd", "if=" + image, "of=" + disk, "bs=1M", "seek=%d" % (start * SECTOR // MIB),
        "conv=notrunc,sparse", "status=none")
    os.unlink(image)


def build_disk(outdir, index, size, label, specs, disk_id):
    """SPECS: (role, sectors, type, maker or None, name, uuid). Partitions
    follow each other from sector 2048."""
    disk = os.path.join(outdir, "disk%d.raw" % index)
    if os.path.exists(disk):
        os.unlink(disk)
    with open(disk, "wb") as handle:
        handle.truncate(size)
    parts = []
    start = 2048
    for number, (role, sectors, ptype, maker, name, uuid) in enumerate(specs, 1):
        part = {"number": number, "start": start, "sectors": sectors, "type": ptype, "role": role,
                "name": name, "uuid": uuid, "files": {}}
        if label == "dos" and role == "windows":
            part["bootable"] = True
        if maker:
            image = os.path.join(outdir, "part%d-%d.img" % (index, number))
            info, files = maker(image, sectors * SECTOR)
            part.update(info)
            part["files"] = files
            parts.append((part, image))
        else:
            parts.append((part, None))
        start += sectors
    if label:
        sfdisk(disk, label, [p for p, _ in parts], disk_id)
    for part, image in parts:
        if image:
            place(disk, image, part["start"])
    return {"file": os.path.basename(disk), "size": size, "table": label, "id": disk_id,
            "partitions": [p for p, _ in parts]}


def filesystem(kind, label, outdir, seed):
    def maker(image, size):
        root = os.path.join(outdir, "tree-" + seed)
        files, blobs = tree(root, kind, seed)
        info = (make_ntfs if kind in ("windows", "ntfs-data") else make_ext4)(image, size, label, root)
        shutil.rmtree(root)
        # The pseudo-random files and their seed: the broken-case checks
        # find their data on the disk to change one byte of it.
        info.update({"seed": seed, "blobs": blobs})
        return info, files
    return maker


def main(argv):
    if len(argv) != 3 or argv[1] not in FIXTURES:
        sys.stderr.write(__doc__)
        return 2
    name, outdir = argv[1], argv[2]
    os.makedirs(outdir, exist_ok=True)
    disks = []
    if name == "mbr":
        disks.append(build_disk(outdir, 0, 64 * GIB, "dos", [
            ("windows", 32 * GIB // SECTOR, "7", filesystem("windows", "Windows", outdir, "mbr-windows"), "", ""),
            ("linux", 6 * GIB // SECTOR, "83", filesystem("linux", "Linux", outdir, "mbr-linux"), "", ""),
        ], "0x5e1fa001"))
    elif name == "gpt":
        def esp(image, size):
            return make_esp(image, size, outdir)
        disks.append(build_disk(outdir, 0, 64 * GIB, "gpt", [
            ("esp", 260 * MIB // SECTOR, ESP_TYPE, esp, "EFI system partition",
             "5ad1e7c0-0b1d-4e5f-9a3c-0e5f1d2c3b4a"),
            ("msr", 16 * MIB // SECTOR, MSR_TYPE, None, "Microsoft reserved partition",
             "6b2f8e11-3c4d-4a5b-8c6d-7e8f9a0b1c2d"),
            ("windows", 8 * GIB // SECTOR, BASIC_DATA_TYPE, filesystem("windows", "Windows", outdir, "gpt-windows"),
             "Basic data partition", "7e3a9b51-2c4d-4f60-8a1b-9c0d1e2f3a4b"),
            ("linux", 30 * GIB // SECTOR, LINUX_TYPE, filesystem("linux", "Linux", outdir, "gpt-linux"),
             "Linux", "8f4bac62-3d5e-4071-9b2c-ad1e2f3a4b5c"),
        ], "0c0ffee0-1234-4abc-8def-0123456789ab"))
    elif name == "multi":
        disks.append(build_disk(outdir, 0, 32 * GIB, "gpt", [
            ("data", 12 * GIB // SECTOR, LINUX_TYPE, filesystem("data", "Data", outdir, "multi-ext4"),
             "Data", "9a5cbd73-4e6f-4182-8c3d-be2f3a4b5c6d"),
            ("data", 12 * GIB // SECTOR, BASIC_DATA_TYPE, filesystem("ntfs-data", "Shared", outdir, "multi-ntfs"),
             "Shared", "ab6dce84-5f70-4293-9d4e-cf3a4b5c6d7e"),
        ], "1d1ffee1-2345-4bcd-9ef0-123456789abc"))
        disks.append(build_disk(outdir, 1, 40 * GIB, None, [], ""))
    else:
        disks.append(build_disk(outdir, 0, 40 * GIB, None, [], ""))
    for disk, model in zip(disks, MODELS[name]):
        disk["model"] = model
        disk["serial"] = "DT%s%d" % (name.upper(), disks.index(disk))
    with open(os.path.join(outdir, "fixture.json"), "w") as handle:
        json.dump({"fixture": name, "disks": disks}, handle, indent=1)
    for leftover in ("esp", "standin-windows.cfg", "standin-windows.efi"):
        path = os.path.join(outdir, leftover)
        if os.path.isdir(path):
            shutil.rmtree(path)
        elif os.path.exists(path):
            os.unlink(path)
    print("fixture %s in %s" % (name, outdir))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
