#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""The checks of the Disk page tests (ADR-0421): what the page shows, and
what an installation left on the disks compared with the fixture.

Usage: diskcheck.py spec CASE
           the case's fixture, firmware and Secure Boot (on, off or -)
       diskcheck.py page CASE DUMP FIXTURE [ORDER]
           the page as the test read it (DUMP: JSON lines of pagectl.py
           dump) against the case and its fixture (fixture.json): disks
           named "<model>, <size>", no device names or file system words in
           the default view, nothing chosen when the disk holds anything;
           ORDER: the live system's `lsblk -d -n -P -o NAME,MODEL,TYPE`,
           the order the page lists several disks in
       diskcheck.py images CASE CASEDIR FIXTUREDIR
           the disks after the installation (CASEDIR/disk<N>.raw, with
           CASEDIR/choice.json, what the test chose on the page) against
           the fixture's disks; runs in the build container (sfdisk, blkid,
           ntfs-3g, e2fsprogs, mtools)

       diskcheck.py broken CASE CASEDIR FIXTUREDIR
       diskcheck.py broken-page CASE DUMP FIXTURE [ORDER]
           every check above once more on a deliberately broken copy (a byte
           changed in a disk that must be untouched, in a known file, in a
           file system's metadata; a page with a way chosen, a device name,
           a file system word): each variant must fail the check it breaks

Prints one line per check ("ok" or "FAIL") and exits 1 when one fails.
"""

import hashlib
import json
import os
import re
import subprocess
import sys
import tempfile

SECTOR = 512
MIB = 1024 ** 2
GIB = 1024 ** 3
# The new system's partition may differ from the size chosen on the page by
# the alignment Calamares and KPMcore apply (1 MiB) at both ends.
TOLERANCE = 4 * MIB
PRODUCT = os.environ.get("DISTRO_NAME", "SelvaraOS")
DISTRO_ID = os.environ.get("DISTRO_ID", "selvara")

# Each case: its fixture, firmware (Secure Boot on or off on UEFI), the disk
# installed on, the way chosen on the page (its title in English) and the
# fixture partition it acts on.
CASES = {
    "bios-next": {"fixture": "mbr", "firmware": "bios", "disk": 0, "action": "alongside",
                  "title": "Install next to Windows and Stand-in Linux 1.0", "target": None},
    "bios-erase": {"fixture": "mbr", "firmware": "bios", "disk": 0, "action": "erase",
                   "title": "Erase the whole disk", "target": None},
    "shrink-ntfs": {"fixture": "mbr", "firmware": "bios", "disk": 0, "action": "shrink",
                    "title": "Make Windows smaller and install next to it", "target": 1},
    "shrink-ext4": {"fixture": "gpt", "firmware": "uefi", "secureboot": False, "disk": 0, "action": "shrink",
                    "title": "Make Stand-in Linux 1.0 smaller and install next to it", "target": 4},
    "replace": {"fixture": "gpt", "firmware": "uefi", "secureboot": False, "disk": 0, "action": "replace",
                "title": "Replace Stand-in Linux 1.0", "target": 4},
    "multidisk": {"fixture": "multi", "firmware": "uefi", "secureboot": True, "disk": 1, "action": "erase",
                  "title": "Erase the whole disk", "target": None},
    "manual": {"fixture": "empty", "firmware": "uefi", "secureboot": True, "disk": 0, "action": "manual",
               "title": "Divide the disk yourself", "target": None},
}
DISK_NAME = re.compile(r"^(?P<model>.+), (?P<size>[0-9][0-9.,]*) (?P<unit>MB|GB|TB)$")
DEVICE_WORDS = re.compile(r"/dev/|\b(sd|vd|hd|xvd)[a-z]{1,2}[0-9]*\b|\bnvme[0-9]|\bmmcblk[0-9]")
FS_WORDS = re.compile(r"\b(EFI|ESP|GPT|MBR|msdos|FAT|FAT16|FAT32|vfat|apfs|hfs\+?|btrfs|ntfs|ext[234]|xfs|"
                      r"swap|LUKS|partition table)\b", re.IGNORECASE)


class Report:
    def __init__(self):
        self.failed = 0

    def check(self, ok, name, detail=""):
        print("%-4s %s%s" % ("ok" if ok else "FAIL", name, (": " + detail) if detail else ""), flush=True)
        if not ok:
            self.failed += 1
        return ok


# The page ------------------------------------------------------------------

def readable_model(model):
    """DiskChoice.cpp readableModel: words only in capitals (four letters or
    more) get one capital."""
    words = model.split()
    return " ".join(w[0] + w[1:].lower() if re.fullmatch(r"[A-Z]{4,}", w) else w for w in words)


def size_text(size):
    """partition.qml sizeText, in English."""
    if size >= 1e12:
        return "%.1f TB" % (size / 1e12)
    if size >= 1e10:
        return "%d GB" % round(size / 1e9)
    if size >= 1e9:
        return "%.1f GB" % (size / 1e9)
    return "%d MB" % max(1, round(size / 1e6))


def disk_label(disk):
    return "%s, %s" % (readable_model(disk["model"]), size_text(disk["size"]))


def page_nodes(path):
    with open(path) as handle:
        return [json.loads(line) for line in handle if line.strip().startswith("{")]


def option_rows(nodes, disks):
    """The ways to install: the radio rows that are not disk buttons."""
    labels = {disk_label(d) for d in disks}
    return [n for n in nodes if n["role"] == "radio button" and n["name"] not in labels]


def holds_anything(disk):
    return bool(disk["partitions"])


def guest_order(text):
    """The disks in the order the live system names them (sda, sdb), from
    `lsblk -d -n -P -o NAME,MODEL,TYPE`; the page lists them that way, and
    which fixture disk is first depends on how the machine numbers its
    controller ports."""
    found = []
    for line in text.splitlines():
        fields = dict(re.findall(r'(\w+)="([^"]*)"', line))
        if fields.get("TYPE") == "disk" and fields.get("MODEL"):
            found.append((fields["NAME"], fields["MODEL"].strip()))
    return [model for _, model in sorted(found)]


def in_guest_order(disks, order):
    if not order:
        return list(disks)
    rank = {model.upper(): index for index, model in enumerate(order)}
    return sorted(disks, key=lambda d: rank.get(d["model"].upper(), len(rank)))


def selected_disk(nodes, disks):
    """The disk the page shows: the one whose button is checked, or the only
    one."""
    for disk in disks:
        for node in nodes:
            if node["role"] == "radio button" and node["name"] == disk_label(disk) and "checked" in node["states"]:
                return disk
    return disks[0] if len(disks) == 1 else None


def check_choice(report, disk, nodes, disks, where=""):
    """What the page holds for one disk: nothing chosen, and Continue
    waiting, when the disk holds anything; erasing, already chosen, when it
    holds nothing."""
    rows = option_rows(nodes, disks)
    chosen = [r["name"] for r in rows if "checked" in r["states"]]
    proceed = [n for n in nodes if n["role"] == "push button" and n["name"] == "Continue"]
    can_continue = bool(proceed) and "enabled" in proceed[0]["states"]
    label = disk_label(disk)
    if holds_anything(disk):
        report.check(bool(rows) and not chosen, "page: nothing chosen on a disk that holds something%s" % where,
                     "%s: ways %s, chosen %s" % (label, [r["name"] for r in rows], chosen))
        report.check(bool(proceed) and not can_continue, "page: Continue waits for a choice%s" % where,
                     "%s: Continue %s" % (label, proceed[0]["states"] if proceed else "not found"))
    else:
        report.check(chosen == ["Erase the whole disk"], "page: an empty disk is erased, already chosen%s" % where,
                     "%s: chosen %s" % (label, chosen))
    return report


def check_page(report, case, nodes, fixture, order=None):
    """order: the disks' models in the live system's order (guest_order)."""
    disks = fixture["disks"]
    texts = [(n["role"], n["name"]) for n in nodes] + [(n["role"], n["description"]) for n in nodes]
    expected = [disk_label(d) for d in in_guest_order(disks, order)]
    if len(disks) > 1:
        shown = [n["name"] for n in nodes if n["role"] == "radio button" and DISK_NAME.match(n["name"])]
        report.check(shown == expected, "page: the disks are named <model>, <size>, in the system's order",
                     "shown %s, expected %s" % (shown, expected))
    else:
        shown = [n["name"] for n in nodes if n["name"] == expected[0]]
        report.check(bool(shown), "page: the disk is named <model>, <size>",
                     "expected %r, page names: %s" % (expected[0], sorted({n["name"] for n in nodes if n["name"]})[:40]))
    devices = sorted({text for _, text in texts if text and DEVICE_WORDS.search(text)})
    report.check(not devices, "page: no device names in the default view", "; ".join(devices))
    jargon = sorted({text for _, text in texts if text and FS_WORDS.search(text)})
    report.check(not jargon, "page: no file system or partition table words in the default view",
                 "; ".join(jargon))
    shown_disk = selected_disk(nodes, disks)
    if len(disks) > 1:
        report.check(shown_disk is not None, "page: the disk shown is the one marked as chosen",
                     "no disk button is checked" if shown_disk is None else disk_label(shown_disk))
    # The first listed disk is the one the page opens on.
    check_choice(report, shown_disk or in_guest_order(disks, order)[0], nodes, disks)
    return report


# The disks -----------------------------------------------------------------

def table(path):
    """sfdisk's view of the partition table, or None without one."""
    result = subprocess.run(["sfdisk", "-J", path], capture_output=True, text=True)
    if result.returncode != 0:
        return None
    data = json.loads(result.stdout)["partitiontable"]
    for part in data.get("partitions", []):
        part["type"] = str(part["type"]).upper()
        part["uuid"] = str(part.get("uuid", "")).upper()
    return data


def probe(path, start, sectors):
    result = subprocess.run(["blkid", "-p", "-O", str(start * SECTOR), "-S", str(sectors * SECTOR),
                             "-o", "export", path], capture_output=True, text=True)
    values = {}
    for line in result.stdout.splitlines():
        if "=" in line:
            key, value = line.split("=", 1)
            values[key] = value
    return values


def data_extents(handle, offset, length):
    """The parts of [offset, offset+length) that hold data in a sparse
    file, as (start, end) pairs."""
    fd = handle.fileno()
    end = offset + length
    position = offset
    extents = []
    while position < end:
        try:
            start = os.lseek(fd, position, os.SEEK_DATA)
        except OSError:
            break
        if start >= end:
            break
        stop = min(os.lseek(fd, start, os.SEEK_HOLE), end)
        extents.append((start - offset, stop - offset))
        position = stop
    return extents


def merge(first, second):
    spans = sorted(first + second)
    merged = []
    for start, stop in spans:
        if merged and start <= merged[-1][1]:
            merged[-1] = (merged[-1][0], max(merged[-1][1], stop))
        else:
            merged.append((start, stop))
    return merged


def first_difference(path_a, offset_a, path_b, offset_b, length):
    """None when both ranges hold the same bytes, else the offset (within
    the range) of the first byte that differs. Ranges that are holes in
    both files are zero in both."""
    with open(path_a, "rb") as a, open(path_b, "rb") as b:
        size_b = os.fstat(b.fileno()).st_size
        if offset_b + length > size_b:
            return max(0, size_b - offset_b)
        for start, stop in merge(data_extents(a, offset_a, length), data_extents(b, offset_b, length)):
            position = start
            while position < stop:
                chunk = min(4 * MIB, stop - position)
                a.seek(offset_a + position)
                b.seek(offset_b + position)
                block_a, block_b = a.read(chunk), b.read(chunk)
                if block_a != block_b:
                    for index, (x, y) in enumerate(zip(block_a, block_b)):
                        if x != y:
                            return position + index
                    return position + min(len(block_a), len(block_b))
                position += chunk
    return None


def extract(path, start, sectors, directory):
    """The partition as a sparse file of its own (for ntfs-3g's tools)."""
    out = os.path.join(directory, "part-%d.img" % start)
    with open(path, "rb") as source, open(out, "wb") as target:
        target.truncate(sectors * SECTOR)
        for begin, stop in data_extents(source, start * SECTOR, sectors * SECTOR):
            source.seek(start * SECTOR + begin)
            target.seek(begin)
            left = stop - begin
            while left > 0:
                block = source.read(min(4 * MIB, left))
                target.write(block)
                left -= len(block)
    return out


def file_sums(kind, image, start, files, directory, sectors):
    """{path: sha256 or None} of FILES read from the file system."""
    sums = {}
    if kind == "ntfs":
        part = extract(image, start, sectors, directory)
        for name in files:
            # ntfsresize marks a resized volume for Windows' own check at its
            # next start (dirty); reading it needs --force.
            result = subprocess.run(["ntfscat", "--force", part, "/" + name], capture_output=True)
            sums[name] = hashlib.sha256(result.stdout).hexdigest() if result.returncode == 0 else None
        os.unlink(part)
    elif kind == "ext4":
        device = "%s?offset=%d" % (image, start * SECTOR)
        for name in files:
            result = subprocess.run(["debugfs", "-R", "cat /" + name, device], capture_output=True)
            ok = result.returncode == 0 and b"File not found" not in result.stderr
            sums[name] = hashlib.sha256(result.stdout).hexdigest() if ok else None
    elif kind == "vfat":
        device = "%s@@%d" % (image, start * SECTOR)
        for name in files:
            result = subprocess.run(["mtype", "-i", device, "::/" + name], capture_output=True)
            sums[name] = hashlib.sha256(result.stdout).hexdigest() if result.returncode == 0 else None
    return sums


def fs_clean(kind, image, start, sectors, directory):
    """(clean, output) of the file system's own read-only check."""
    if kind == "ext4":
        result = subprocess.run(["e2fsck", "-f", "-n", "%s?offset=%d" % (image, start * SECTOR)],
                                capture_output=True, text=True)
        return result.returncode == 0, (result.stdout + result.stderr).strip()
    if kind == "ntfs":
        part = extract(image, start, sectors, directory)
        fix = subprocess.run(["ntfsfix", "-n", part], capture_output=True, text=True)
        info = subprocess.run(["ntfsresize", "--info", "--force", "--no-progress-bar", part],
                              capture_output=True, text=True)
        os.unlink(part)
        output = (fix.stdout + fix.stderr + info.stdout + info.stderr).strip()
        return fix.returncode == 0 and info.returncode == 0 and "consistency" in info.stdout, output
    return False, "no check for %s" % kind


def find_part(after, start):
    for part in (after or {}).get("partitions", []):
        if part["start"] == start:
            return part
    return None


def entry_same(before, part, label):
    """The table entry of a kept partition: place and type, and on GPT its
    identifiers and name."""
    if part is None:
        return False, "missing"
    fields = [("start", before["start"], part["start"]), ("size", before["sectors"], part["size"])]
    if label == "gpt":
        fields += [("type", before["type"].upper(), part["type"]), ("uuid", before["uuid"].upper(), part["uuid"]),
                   ("name", before["name"], part.get("name", ""))]
    else:
        fields += [("type", before["type"].upper(), part["type"].upper())]
    wrong = ["%s %s -> %s" % (n, a, b) for n, a, b in fields if a != b]
    return not wrong, "; ".join(wrong)


def check_kept(report, fixture_dir, case_dir, disk, after, number):
    before = disk["partitions"][number - 1]
    part = find_part(after, before["start"])
    ok, detail = entry_same(before, part, disk["table"])
    name = "disk %s part %d (%s)" % (disk["file"], number, before["role"])
    report.check(ok, name + ": table entry unchanged", detail)
    difference = first_difference(os.path.join(fixture_dir, disk["file"]), before["start"] * SECTOR,
                                  os.path.join(case_dir, disk["file"]), before["start"] * SECTOR,
                                  before["sectors"] * SECTOR)
    report.check(difference is None, name + ": every byte unchanged",
                 "" if difference is None else "first difference at byte %d of the partition" % difference)


def check_files(report, kind, image, start, sectors, files, name, directory):
    sums = file_sums(kind, image, start, files, directory, sectors)
    wrong = sorted(f for f, digest in files.items() if sums.get(f) != digest)
    report.check(not wrong, name + ": %d known files byte for byte" % len(files),
                 ("changed or missing: %s" % ", ".join(wrong)) if wrong else "")


def check_new(report, image, part, expected_size, name):
    """The new system's partition: Btrfs (or LUKS), and its size."""
    if part is None:
        report.check(False, name + ": found", "no new partition")
        return
    fs = probe(image, part["start"], part["size"]).get("TYPE", "")
    report.check(fs in ("btrfs", "crypto_LUKS"), name + ": holds the new system", "file system %r" % fs)
    if expected_size is not None:
        size = part["size"] * SECTOR
        report.check(abs(size - expected_size) <= TOLERANCE, name + ": size as chosen on the page",
                     "%d bytes, chosen %d (difference %d)" % (size, expected_size, size - expected_size))


def esp_checks(report, fixture_dir, case_dir, disk, after, directory):
    """The shared EFI system partition: never formatted (same volume id and
    place), the other system's files byte for byte, ours added."""
    esp = disk["partitions"][0]
    image = os.path.join(case_dir, disk["file"])
    part = find_part(after, esp["start"])
    ok, detail = entry_same(esp, part, disk["table"])
    report.check(ok, "EFI system partition: table entry unchanged", detail)
    values = probe(image, esp["start"], esp["sectors"])
    expected_id = esp["volume_id"][:4] + "-" + esp["volume_id"][4:]
    report.check(values.get("TYPE") == "vfat" and values.get("UUID") == expected_id,
                 "EFI system partition: not formatted (same volume id)",
                 "type %s, id %s, fixture %s" % (values.get("TYPE"), values.get("UUID"), expected_id))
    check_files(report, "vfat", image, esp["start"], esp["sectors"], esp["files"],
                "EFI system partition: the other system's", directory)
    ours = file_sums("vfat", image, esp["start"], {"EFI/%s/shimx64.efi" % DISTRO_ID: "",
                                                     "EFI/%s/grubx64.efi" % DISTRO_ID: ""}, directory, esp["sectors"])
    report.check(all(ours.values()), "EFI system partition: holds our start-up files", str(sorted(ours)))


def new_parts(disk, after):
    """Partitions of the disk after the installation that the fixture did
    not have at that place."""
    starts = {p["start"] for p in disk["partitions"]}
    return [p for p in (after or {}).get("partitions", []) if p["start"] not in starts]


def check_images(report, case, case_dir, fixture_dir):
    spec = CASES[case]
    fixture = json.load(open(os.path.join(fixture_dir, "fixture.json")))
    choice = json.load(open(os.path.join(case_dir, "choice.json")))
    directory = tempfile.mkdtemp(dir=case_dir, prefix="check-")
    disks = fixture["disks"]
    target_disk = disks[spec["disk"]]
    image = os.path.join(case_dir, target_disk["file"])
    after = table(image)
    report.check(after is not None, "disk %s: has a partition table" % target_disk["file"])
    action = spec["action"]
    target = spec["target"]

    # Every disk the installation was not on: every byte as before.
    for index, disk in enumerate(disks):
        if index == spec["disk"]:
            continue
        difference = first_difference(os.path.join(fixture_dir, disk["file"]), 0,
                                      os.path.join(case_dir, disk["file"]), 0, disk["size"])
        report.check(difference is None, "disk %s (%s, not chosen): every byte unchanged" % (disk["file"], disk["model"]),
                     "" if difference is None else "first difference at byte %d" % difference)

    if action == "erase":
        parts = (after or {}).get("partitions", [])
        expected_label = "gpt" if spec["firmware"] == "uefi" else "dos"
        report.check(after is not None and after["label"] == expected_label,
                     "erased disk: new %s partition table" % expected_label,
                     "label %s" % (after or {}).get("label"))
        kinds = [probe(image, p["start"], p["size"]).get("TYPE", "") for p in parts]
        report.check("btrfs" in kinds or "crypto_LUKS" in kinds, "erased disk: holds the new system", str(kinds))
        old = [k for k in kinds if k in ("ntfs", "ext4")]
        report.check(not old, "erased disk: nothing of the old systems left", str(kinds))
        if spec["firmware"] == "uefi":
            report.check("vfat" in kinds, "erased disk: has its own EFI system partition", str(kinds))
        used = sum(p["size"] for p in parts) * SECTOR
        report.check(used >= 0.95 * target_disk["size"], "erased disk: the new system uses the whole disk",
                     "%d of %d bytes" % (used, target_disk["size"]))
    elif action == "manual":
        parts = (after or {}).get("partitions", [])
        report.check(after is not None and after["label"] == "gpt", "manual: GPT partition table as created",
                     "label %s" % (after or {}).get("label"))
        found = {}
        for p in parts:
            found.setdefault(probe(image, p["start"], p["size"]).get("TYPE", ""), []).append(p)
        esp = found.get("vfat", [])
        report.check(len(esp) == 1 and esp[0]["type"] == "C12A7328-F81F-11D2-BA4B-00A0C93EC93B",
                     "manual: one FAT32 EFI system partition", str([(p["type"], p["size"]) for p in esp]))
        if esp:
            size = esp[0]["size"] * SECTOR
            report.check(abs(size - choice["esp_size"]) <= TOLERANCE, "manual: EFI system partition of the size typed",
                         "%d bytes, typed %d" % (size, choice["esp_size"]))
        report.check(len(found.get("btrfs", [])) == 1, "manual: one Btrfs root partition",
                     str({k: len(v) for k, v in found.items()}))
    else:
        for number, part in enumerate(target_disk["partitions"], 1):
            if number == target or part["role"] == "esp":
                continue
            check_kept(report, fixture_dir, case_dir, target_disk, after, number)
        if target_disk["table"] == "gpt":
            esp_checks(report, fixture_dir, case_dir, target_disk, after, directory)
        if action == "alongside":
            last = max(p["start"] + p["sectors"] for p in target_disk["partitions"])
            added = [p for p in new_parts(target_disk, after) if p["start"] >= last]
            report.check(len(added) == 1, "next to: one new partition in the free space", str(added))
            check_new(report, image, added[0] if added else None, choice["size"], "next to: new partition")
        elif action == "replace":
            before = target_disk["partitions"][target - 1]
            part = find_part(after, before["start"])
            report.check(part is not None and abs(part["size"] - before["sectors"]) * SECTOR <= TOLERANCE,
                         "replace: the new system takes the replaced partition's place",
                         str(part))
            check_new(report, image, part, None, "replace: partition")
            report.check(not new_parts(target_disk, after), "replace: no other partition added",
                         str(new_parts(target_disk, after)))
        elif action == "shrink":
            before = target_disk["partitions"][target - 1]
            part = find_part(after, before["start"])
            name = "shrunk %s (%s)" % (before["role"], before["fs"])
            expected = before["sectors"] * SECTOR - choice["size"]
            if report.check(part is not None, name + ": still starts where it did"):
                size = part["size"] * SECTOR
                report.check(abs(size - expected) <= TOLERANCE and size < before["sectors"] * SECTOR,
                             name + ": smaller by the size chosen on the page",
                             "%d bytes, expected %d" % (size, expected))
                report.check(part["type"].upper() == before["type"].upper(), name + ": same partition type",
                             "%s -> %s" % (before["type"], part["type"]))
                values = probe(image, part["start"], part["size"])
                report.check(values.get("TYPE") == before["fs"], name + ": same file system", str(values.get("TYPE")))
                fs_size = int(values.get("FSSIZE", "0"))
                report.check(0 < fs_size <= size, name + ": the file system fits in the partition",
                             "file system %d bytes, partition %d" % (fs_size, size))
                clean, output = fs_clean(before["fs"], image, part["start"], part["size"], directory)
                with open(os.path.join(case_dir, "fsck-%s.txt" % before["fs"]), "w") as handle:
                    handle.write(output + "\n")
                report.check(clean, name + ": file system checks clean", "see fsck-%s.txt" % before["fs"])
                check_files(report, before["fs"], image, part["start"], part["size"], before["files"], name,
                            directory)
                added = [p for p in new_parts(target_disk, after)
                         if before["start"] < p["start"] < before["start"] + before["sectors"]]
                report.check(len(added) == 1, "shrink: one new partition in the space freed", str(added))
                check_new(report, image, added[0] if added else None, choice["size"], "shrink: new partition")
    os.rmdir(directory)
    return report


# Broken copies -------------------------------------------------------------

def flip(path, offset):
    with open(path, "r+b") as handle:
        handle.seek(offset)
        byte = handle.read(1) or b"\0"
        handle.seek(offset)
        handle.write(bytes([byte[0] ^ 0xFF]))


def locate(path, start, sectors, pattern):
    """The byte offset (in the disk) where PATTERN is, inside the partition."""
    with open(path, "rb") as handle:
        for begin, stop in data_extents(handle, start * SECTOR, sectors * SECTOR):
            handle.seek(start * SECTOR + begin)
            position = begin
            tail = b""
            while position < stop:
                block = handle.read(min(16 * MIB, stop - position))
                if not block:
                    break
                found = (tail + block).find(pattern)
                if found >= 0:
                    return start * SECTOR + position - len(tail) + found
                tail = block[-len(pattern):]
                position += len(block)
    return None


def blob_head(seed, relative, size):
    """The first 4 KiB of a fixture's pseudo-random file (fixture.blob)."""
    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    import fixture
    path = os.path.join(tempfile.mkdtemp(), "blob")
    fixture.blob(path, min(size, 4096), "%s-%s" % (seed, relative))
    with open(path, "rb") as handle:
        data = handle.read()
    os.unlink(path)
    os.rmdir(os.path.dirname(path))
    return data


def copy_case(case_dir, name):
    target = os.path.join(case_dir, "broken-" + name)
    subprocess.run(["rm", "-rf", target], check=True)
    os.makedirs(target)
    for entry in os.listdir(case_dir):
        if re.fullmatch(r"disk[0-9]+\.raw|choice\.json", entry):
            subprocess.run(["cp", "--reflink=always", os.path.join(case_dir, entry), target],
                           check=True)
    return target


def expect_failure(report, name, expected, run_check):
    import contextlib
    import io
    inner = Report()
    buffer = io.StringIO()
    with contextlib.redirect_stdout(buffer):
        run_check(inner)
    lines = [line for line in buffer.getvalue().splitlines() if line.startswith("FAIL") and expected in line]
    report.check(bool(lines), "broken %s: the check fails" % name,
                 lines[0] if lines else "no failure of %r (%d failures)" % (expected, inner.failed))


def check_broken(report, case, case_dir, fixture_dir):
    spec = CASES[case]
    fixture = json.load(open(os.path.join(fixture_dir, "fixture.json")))
    disks = fixture["disks"]
    disk = disks[spec["disk"]]
    image = disk["file"]
    variants = []
    after = table(os.path.join(case_dir, image))
    kept = [p for p in disk["partitions"] if p["number"] != spec["target"] and p["role"] != "esp"]
    if spec["action"] in ("alongside", "shrink", "replace") and kept:
        part = kept[0]
        variants.append(("byte in kept part %d" % part["number"], "every byte unchanged",
                         lambda d, p=part: flip(os.path.join(d, image), p["start"] * SECTOR + 3 * MIB + 123)))
    for index, other in enumerate(disks):
        if index != spec["disk"]:
            variants.append(("byte in the disk not chosen", "not chosen",
                             lambda d, o=other: flip(os.path.join(d, o["file"]), 5 * MIB + 7)))
    if spec["action"] in ("alongside", "shrink"):
        def size(d):
            path = os.path.join(d, "choice.json")
            choice = json.load(open(path))
            choice["size"] += GIB
            json.dump(choice, open(path, "w"))
        variants.append(("size other than chosen", "size as chosen", size))
    if spec["action"] == "shrink":
        part = disk["partitions"][spec["target"] - 1]
        now = find_part(after, part["start"])
        relative, length = max(part["blobs"].items(), key=lambda item: item[1])
        head = blob_head(part["seed"], relative, length)

        def file_byte(d, head=head, relative=relative):
            offset = locate(os.path.join(d, image), now["start"], now["size"], head)
            if offset is None:
                raise RuntimeError("the data of %s was not found on the disk" % relative)
            flip(os.path.join(d, image), offset + 100)
        variants.append(("byte in %s" % relative, "known files", file_byte))

        def metadata(d):
            path = os.path.join(d, image)
            base = now["start"] * SECTOR
            if part["fs"] == "ext4":
                # s_free_blocks_count of the superblock: wrong count, wrong
                # checksum.
                flip(path, base + 1024 + 12)
            else:
                with open(path, "rb") as handle:
                    handle.seek(base)
                    boot = handle.read(512)
                cluster = int.from_bytes(boot[11:13], "little") * boot[13]
                mft = int.from_bytes(boot[48:56], "little") * cluster
                # The "FILE" magic of the $MFT's own record.
                flip(path, base + mft)
        variants.append(("%s metadata" % part["fs"], "checks clean", metadata))
    if disk["table"] == "gpt" and spec["action"] != "erase":
        esp = disk["partitions"][0]
        relative = "EFI/Microsoft/Boot/bootmgfw.efi"
        result = subprocess.run(["mtype", "-i", "%s@@%d" % (os.path.join(fixture_dir, image), esp["start"] * SECTOR),
                                 "::/" + relative], capture_output=True, check=True)
        head = result.stdout[:4096]

        def esp_byte(d, head=head, relative=relative):
            offset = locate(os.path.join(d, image), esp["start"], esp["sectors"], head)
            if offset is None:
                raise RuntimeError("the data of %s was not found on the disk" % relative)
            flip(os.path.join(d, image), offset + 200)
        variants.append(("byte in the other system's %s" % relative, "other system's", esp_byte))
    if spec["action"] in ("erase", "manual"):
        def system(d):
            for part in table(os.path.join(d, image))["partitions"]:
                if probe(os.path.join(d, image), part["start"], part["size"]).get("TYPE") in ("btrfs", "vfat"):
                    # Btrfs' superblock (64 KiB) and FAT's boot sector.
                    for offset in (64 * 1024 + 64, 510):
                        flip(os.path.join(d, image), part["start"] * SECTOR + offset)
        variants.append(("new system's file systems damaged",
                         "holds the new system" if spec["action"] == "erase" else "one FAT32", system))
    for index, (name, expected, damage) in enumerate(variants):
        target = copy_case(case_dir, str(index))
        damage(target)
        expect_failure(report, name, expected, lambda inner, t=target: check_images(inner, case, t, fixture_dir))
        subprocess.run(["rm", "-rf", target], check=True)
    return report


def check_broken_page(report, case, nodes, fixture, order=None):
    disks = fixture["disks"]
    variants = []
    rows = option_rows(nodes, disks)
    shown_disk = selected_disk(nodes, disks) or disks[0]
    if holds_anything(shown_disk):
        def chosen(copy):
            for node in option_rows(copy, disks)[:1]:
                node["states"] = sorted(set(node["states"]) | {"checked"})
        variants.append(("a way chosen", "nothing chosen", chosen))

        def enabled(copy):
            for node in copy:
                if node["role"] == "push button" and node["name"] == "Continue":
                    node["states"] = sorted(set(node["states"]) | {"enabled"})
        variants.append(("Continue enabled", "Continue waits", enabled))
    elif rows:
        def unchosen(copy):
            for node in option_rows(copy, disks):
                node["states"] = [s for s in node["states"] if s != "checked"]
        variants.append(("erase not chosen", "already chosen", unchosen))

    def device(copy):
        label = disk_label(shown_disk)
        for node in copy:
            if node["name"] == label:
                node["name"] = "/dev/sda, " + size_text(shown_disk["size"])
    variants.append(("a device name", "no device names", device))
    variants.append(("a disk named by its device", "named <model>, <size>", device))

    def jargon(copy):
        copy.append({"role": "label", "name": "Btrfs", "description": "", "states": ["showing"],
                     "extents": None, "actions": [], "value": None})
    variants.append(("a file system word", "file system", jargon))
    if len(disks) > 1:
        def swapped(copy):
            buttons = [n for n in copy if n["role"] == "radio button" and DISK_NAME.match(n["name"])]
            buttons[0]["name"], buttons[1]["name"] = buttons[1]["name"], buttons[0]["name"]
        variants.append(("disks in another order", "in the system's order", swapped))

        def unmarked(copy):
            for node in copy:
                if node["role"] == "radio button" and DISK_NAME.match(node["name"]):
                    node["states"] = [s for s in node["states"] if s != "checked"]
        variants.append(("no disk marked as chosen", "marked as chosen", unmarked))
    for name, expected, damage in variants:
        copy = json.loads(json.dumps(nodes))
        damage(copy)
        expect_failure(report, name, expected, lambda inner, c=copy: check_page(inner, case, c, fixture, order))
    # An empty disk whose way is not chosen (what the page of an empty disk
    # looks like when it did not choose erasing), checked on its own as for
    # each disk of a several-disk machine.
    empty = {"model": "EMPTY", "size": 1e10, "partitions": []}
    unchosen = json.loads(json.dumps(nodes))
    for node in option_rows(unchosen, disks):
        node["states"] = [st for st in node["states"] if st != "checked"]
    expect_failure(report, "an empty disk with no way chosen", "an empty disk is erased",
                   lambda inner: check_choice(inner, empty, unchosen, disks))
    return report


def main(argv):
    report = Report()
    if len(argv) == 3 and argv[1] == "spec" and argv[2] in CASES:
        spec = CASES[argv[2]]
        secure = "-" if "secureboot" not in spec else ("on" if spec["secureboot"] else "off")
        print(spec["fixture"], spec["firmware"], secure)
        return 0
    if len(argv) in (5, 6) and argv[1] == "page" and argv[2] in CASES:
        order = guest_order(open(argv[5]).read()) if len(argv) == 6 else None
        check_page(report, argv[2], page_nodes(argv[3]), json.load(open(argv[4])), order)
    elif len(argv) == 5 and argv[1] == "images" and argv[2] in CASES:
        check_images(report, argv[2], argv[3], argv[4])
    elif len(argv) == 5 and argv[1] == "broken" and argv[2] in CASES:
        check_broken(report, argv[2], argv[3], argv[4])
    elif len(argv) in (5, 6) and argv[1] == "broken-page" and argv[2] in CASES:
        order = guest_order(open(argv[5]).read()) if len(argv) == 6 else None
        check_broken_page(report, argv[2], page_nodes(argv[3]), json.load(open(argv[4])), order)
    else:
        sys.stderr.write(__doc__)
        return 2
    return 1 if report.failed else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
