#!/usr/bin/python3
# SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
# SPDX-License-Identifier: GPL-3.0-or-later
"""The Temporary folder of @DISTRO_NAME@.

What is put in it stays for a number of days (1 by default) from the moment
it arrived, then goes to the Trash. What went to the Trash from here is
deleted from it 48 hours later, unless that is turned off. Nothing else in
the Trash is ever touched.

Rules the code keeps (tests/temporary/test_engine.py):
- it acts only inside a folder it made and marked itself;
- an item is known by its inode and a random mark written on it;
- ages grow by the clock of the running computer, which setting the date
  cannot move; time spent switched off is taken from the date only when it
  is plausible;
- a link is never followed, a mounted disk is never entered;
- an item is deleted for good only when it is still exactly the one that
  was moved to the Trash from here, with its Trash record unchanged;
- anything in doubt is left where it is.

Usage: @DISTRO_ID@-temporary COMMAND (each prints one line of JSON)
  folder                 make the folder if needed and say where it is
  sync                   take note of what arrived; delete nothing
  run                    what the timer does: sync, then clean up
  list                   the items and the time each has left
  add FILE...            put a copy of each file or folder in Temporary
  remove ID...           delete for good a copy made by "add"
  keep PATH...           move items out of Temporary into Documents
  settings [--days 1|3|7] [--trash-cleanup on|off]
"""

import argparse
import configparser
import contextlib
import ctypes
import errno
import fcntl
import hashlib
import json
import os
import stat
import sys
import time
import urllib.parse
import uuid

APP = "@DISTRO_ID@-temporary"
ITEM_MARK = "user.@DISTRO_ID@.temporary"
FOLDER_MARK = "user.@DISTRO_ID@.temporary-folder"
ADDING = ".@DISTRO_ID@-adding-"
# Written by file managers to remember a view: not an item.
IGNORED = {".directory"}
DAY = 86400
TRASH_AGE = 2 * DAY
DAY_CHOICES = (1, 3, 7)
# Something changed this recently is still being worked on.
QUIET = 3600
# A longer gap than this between two runs on different starts of the
# computer is a wrong date more likely than a computer left off: not counted.
LONGEST_OFF = 45 * DAY
FICLONE = 0x40049409
RENAME_NOREPLACE = 1
NAMES = {"it": "Temporaneo", "de": "Temporär", "es": "Temporal", "fr": "Temporaire", "nl": "Tijdelijk"}


class Refused(Exception):
    """Something the engine will not do; the message is for the person."""


# The clocks, as functions so that the tests can move them.
def boot_clock():
    return time.clock_gettime(time.CLOCK_BOOTTIME)


def wall_clock():
    return time.time()


def boot_id():
    with open("/proc/sys/kernel/random/boot_id", encoding="ascii") as handle:
        return handle.read().strip()


def home():
    return os.path.realpath(os.environ["HOME"])


def xdg(variable, default):
    value = os.environ.get(variable, "")
    return value if value.startswith("/") else os.path.join(home(), default)


def documents_dir():
    path = os.path.join(home(), "Documents")
    with contextlib.suppress(OSError):
        with open(os.path.join(xdg("XDG_CONFIG_HOME", ".config"), "user-dirs.dirs"), encoding="utf-8") as handle:
            for line in handle:
                if line.startswith("XDG_DOCUMENTS_DIR="):
                    value = line.split("=", 1)[1].strip().strip('"').replace("$HOME", home())
                    if value.startswith("/") and os.path.realpath(value) != home():
                        path = value
    return path


def folder_name():
    language = ""
    for variable in ("LANGUAGE", "LC_ALL", "LC_MESSAGES", "LANG"):
        if os.environ.get(variable):
            language = os.environ[variable]
            break
    return NAMES.get(language[:2], "Temporary")


def rename_noreplace(source_fd, source, target_fd, target):
    """rename() that never overwrites."""
    libc = ctypes.CDLL(None, use_errno=True)
    if libc.renameat2(source_fd, os.fsencode(source), target_fd, os.fsencode(target), RENAME_NOREPLACE) != 0:
        code = ctypes.get_errno()
        raise OSError(code, os.strerror(code), target)


@contextlib.contextmanager
def directory(path, parent=None, follow=False):
    flags = os.O_RDONLY | os.O_DIRECTORY | os.O_CLOEXEC | (0 if follow else os.O_NOFOLLOW)
    handle = os.open(path, flags, dir_fd=parent)
    try:
        yield handle
    finally:
        os.close(handle)


def names(handle):
    """Everything in an open directory, from the start: a handle that was
    listed before may otherwise answer with nothing."""
    os.lseek(handle, 0, os.SEEK_SET)
    return os.listdir(handle)


def look(parent, name):
    """lstat() inside an open directory, or None."""
    try:
        return os.stat(name, dir_fd=parent, follow_symlinks=False)
    except FileNotFoundError:
        return None


def inside(parent, name):
    return f"/proc/self/fd/{parent}/{name}"


def read_mark(path, mark=ITEM_MARK):
    try:
        return os.getxattr(path, mark, follow_symlinks=False).decode("ascii")
    except (OSError, UnicodeDecodeError):
        return None


def write_mark(path, value, mark=ITEM_MARK):
    try:
        os.setxattr(path, mark, value.encode("ascii"), follow_symlinks=False)
        return True
    except OSError:
        return False


def folder_mark(path):
    """A new mark for our folder at path. It remembers where it was made, so
    that a copy of the folder made by the person is never taken for ours."""
    return uuid.uuid4().hex + ":" + hashlib.sha256(os.fsencode(path)).hexdigest()[:16]


def made_here(mark, path):
    return bool(mark) and mark.partition(":")[2] == folder_mark(path).partition(":")[2]


def unique(parent, name):
    """The first of "name", "name 2", ... that is free in the directory."""
    stem, extension = os.path.splitext(name)
    if not stem or len(extension) > 12:
        stem, extension = name, ""
    candidate = name
    number = 1
    while look(parent, candidate) is not None:
        number += 1
        candidate = f"{stem} {number}{extension}"
    return candidate


def walk(parent, name):
    """(relative name, lstat) of an item and all in it; links not followed."""
    info = os.stat(name, dir_fd=parent, follow_symlinks=False)
    yield "", info
    if stat.S_ISDIR(info.st_mode):
        with directory(name, parent) as handle:
            for child in sorted(names(handle)):
                for below, found in walk(handle, child):
                    yield os.path.join(child, below) if below else child, found


def fingerprint(parent, name):
    digest = hashlib.sha256()
    for relative, info in walk(parent, name):
        size = 0 if stat.S_ISDIR(info.st_mode) else info.st_size
        modified = 0 if stat.S_ISDIR(info.st_mode) else info.st_mtime_ns
        digest.update(os.fsencode(relative) + f"\0{stat.S_IFMT(info.st_mode)}\0{size}\0{modified}\n".encode())
    return digest.hexdigest()


def open_things():
    """What the person's programs hold open: identities and paths."""
    identities, paths = set(), set()
    own = str(os.getpid())
    for entry in os.listdir("/proc"):
        if not entry.isdigit() or entry == own:
            continue
        base = f"/proc/{entry}"
        links = [f"{base}/cwd"]
        with contextlib.suppress(OSError):
            links += [f"{base}/fd/{number}" for number in os.listdir(f"{base}/fd")]
        for link in links:
            with contextlib.suppress(OSError):
                info = os.stat(link)
                identities.add((info.st_dev, info.st_ino))
        with contextlib.suppress(OSError):
            with open(f"{base}/maps", encoding="utf-8", errors="surrogateescape") as handle:
                for line in handle:
                    fields = line.rstrip("\n").split(None, 5)
                    if len(fields) == 6 and fields[5].startswith("/"):
                        paths.add(fields[5])
    return identities, paths


def in_use(parent, name, path, held):
    identities, paths = held
    try:
        if any((info.st_dev, info.st_ino) in identities for _, info in walk(parent, name)):
            return True
    except OSError:
        return True
    return any(open_path == path or open_path.startswith(path + "/") for open_path in paths)


def changed_recently(parent, name, now):
    try:
        return any(max(info.st_ctime, info.st_mtime) > now - QUIET for _, info in walk(parent, name))
    except OSError:
        return True


def mount_points():
    with open("/proc/self/mountinfo", "rb") as handle:
        for line in handle:
            point = line.split()[4]
            for escaped, plain in ((b"\\040", b" "), (b"\\011", b"\t"), (b"\\012", b"\n"), (b"\\134", b"\\")):
                point = point.replace(escaped, plain)
            yield os.fsdecode(point)


def delete_tree(parent, name, path):
    """Deletes one item for good. Never follows a link; refuses outright when
    a disk or another folder is mounted anywhere in it."""
    real = os.path.join(os.path.realpath(os.path.dirname(path)), os.path.basename(path))
    if any(point == real or point.startswith(real + "/") for point in mount_points()):
        raise Refused("A disk is attached inside this folder, so it was left as it is.")
    device = os.fstat(parent).st_dev
    if any(info.st_dev != device for _, info in walk(parent, name)):
        raise Refused("A disk is attached inside this folder, so it was left as it is.")
    _delete(parent, name, device)


def _delete(parent, name, device):
    info = os.stat(name, dir_fd=parent, follow_symlinks=False)
    if info.st_dev != device:
        raise Refused("A disk is attached inside this folder, so it was left as it is.")
    if not stat.S_ISDIR(info.st_mode):
        os.unlink(name, dir_fd=parent)
        return
    with directory(name, parent) as handle:
        opened = os.fstat(handle)
        if (opened.st_dev, opened.st_ino) != (info.st_dev, info.st_ino):
            raise Refused("The folder changed while it was being removed.")
        if opened.st_mode & stat.S_IRWXU != stat.S_IRWXU:
            os.fchmod(handle, stat.S_IMODE(opened.st_mode) | stat.S_IRWXU)
        for child in names(handle):
            _delete(handle, child, device)
    os.rmdir(name, dir_fd=parent)


def copy_item(source_parent, source, target_parent, target):
    """Copies a file, folder or link. A file shares its blocks with the
    original where the disk allows it (no time, no space)."""
    info = os.stat(source, dir_fd=source_parent, follow_symlinks=False)
    if stat.S_ISLNK(info.st_mode):
        os.symlink(os.readlink(source, dir_fd=source_parent), target, dir_fd=target_parent)
        return
    if stat.S_ISDIR(info.st_mode):
        os.mkdir(target, 0o700, dir_fd=target_parent)
        with directory(source, source_parent) as inner, directory(target, target_parent) as made:
            for child in names(inner):
                copy_item(inner, child, made, child)
            os.fchmod(made, stat.S_IMODE(info.st_mode) | stat.S_IRWXU)
            os.utime(made, ns=(info.st_atime_ns, info.st_mtime_ns))
        return
    if not stat.S_ISREG(info.st_mode):
        raise Refused("Only files and folders can be copied.")
    reader = os.open(source, os.O_RDONLY | os.O_NOFOLLOW | os.O_CLOEXEC | os.O_NONBLOCK, dir_fd=source_parent)
    try:
        writer = os.open(target, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_CLOEXEC, 0o600, dir_fd=target_parent)
        try:
            try:
                fcntl.ioctl(writer, FICLONE, reader)
            except OSError:
                while True:
                    block = os.read(reader, 1 << 20)
                    if not block:
                        break
                    view = memoryview(block)
                    while view:
                        view = view[os.write(writer, view):]
            os.fchmod(writer, stat.S_IMODE(info.st_mode) | stat.S_IRUSR | stat.S_IWUSR)
            os.utime(writer, ns=(info.st_atime_ns, info.st_mtime_ns))
        finally:
            os.close(writer)
    finally:
        os.close(reader)


class Engine:
    def __init__(self):
        self.state_dir = os.path.join(xdg("XDG_STATE_HOME", ".local/state"), APP)
        self.state_path = os.path.join(self.state_dir, "state.json")
        self.config_path = os.path.join(xdg("XDG_CONFIG_HOME", ".config"), APP + "rc")
        self.trash = os.path.join(xdg("XDG_DATA_HOME", ".local/share"), "Trash")
        self.days = 1
        self.cleanup = True
        self.state = {}

    # Settings and state.

    def read_settings(self):
        parser = configparser.ConfigParser(interpolation=None)
        parser.optionxform = str
        try:
            parser.read(self.config_path, encoding="utf-8")
            section = parser["General"] if parser.has_section("General") else {}
            days = int(section.get("Days", "1"))
            self.days = days if days in DAY_CHOICES else 7
            self.cleanup = section.get("TrashCleanup", "true").lower() == "true"
        except (configparser.Error, ValueError, UnicodeDecodeError):
            # A settings file that cannot be read keeps the most.
            self.days, self.cleanup = 7, False

    def write_settings(self):
        os.makedirs(os.path.dirname(self.config_path), exist_ok=True)
        with open(self.config_path + ".new", "w", encoding="utf-8") as handle:
            handle.write(f"[General]\nDays={self.days}\nTrashCleanup={'true' if self.cleanup else 'false'}\n")
        os.replace(self.config_path + ".new", self.config_path)

    def load(self):
        self.state = {"version": 1, "tick": None, "folder": None, "items": {}, "trashed": []}
        try:
            with open(self.state_path, encoding="utf-8") as handle:
                saved = json.load(handle)
            if saved.get("version") == 1:
                self.state.update(saved)
        except (OSError, ValueError, AttributeError):
            # Without the state everything starts again as just arrived.
            pass

    def save(self):
        temporary = self.state_path + ".new"
        handle = os.open(temporary, os.O_WRONLY | os.O_CREAT | os.O_TRUNC | os.O_CLOEXEC, 0o600)
        with os.fdopen(handle, "w", encoding="utf-8") as stream:
            json.dump(self.state, stream)
            stream.flush()
            os.fsync(stream.fileno())
        os.replace(temporary, self.state_path)

    @contextlib.contextmanager
    def session(self):
        """One at a time: lock, read, count the time passed, note arrivals."""
        os.makedirs(self.state_dir, mode=0o700, exist_ok=True)
        lock = os.open(os.path.join(self.state_dir, "lock"), os.O_WRONLY | os.O_CREAT | os.O_CLOEXEC, 0o600)
        try:
            fcntl.flock(lock, fcntl.LOCK_EX)
            self.read_settings()
            self.load()
            path = self.ensure_folder()
            self.tick()
            with directory(path) as folder:
                self.scan(folder)
                self.save()
                yield folder, path
            self.save()
        finally:
            os.close(lock)

    # The folder.

    def ensure_folder(self):
        known = self.state["folder"]
        if known:
            path = known["path"]
            if os.path.isdir(path) and not os.path.islink(path):
                info = os.lstat(path)
                mark = read_mark(path, FOLDER_MARK)
                if (known["mark"] and mark == known["mark"]) or (not known["mark"] and (info.st_dev, info.st_ino) == (known["dev"], known["ino"])):
                    return path
        # Gone, or no longer ours: its items are forgotten with it.
        self.state["items"] = {}
        base = folder_name()
        for number in range(1, 100):
            path = os.path.join(home(), base if number == 1 else f"{base} {number}")
            try:
                os.mkdir(path, 0o700)
            except FileExistsError:
                if os.path.islink(path) or not os.path.isdir(path):
                    continue
                # Only an empty folder, or the one we made at this very
                # place. A folder of the person's with things in it is never
                # taken over.
                if not made_here(read_mark(path, FOLDER_MARK), path) and os.listdir(path):
                    continue
            found = read_mark(path, FOLDER_MARK)
            mark = found if made_here(found, path) else folder_mark(path)
            if not write_mark(path, mark, FOLDER_MARK):
                mark = None
            info = os.lstat(path)
            self.state["folder"] = {"path": path, "mark": mark, "dev": info.st_dev, "ino": info.st_ino}
            return path
        raise Refused("The Temporary folder could not be made.")

    # Time.

    def tick(self):
        now = {"boot_id": boot_id(), "boot": boot_clock(), "wall": wall_clock()}
        before = self.state["tick"]
        step = 0.0
        if before:
            if before["boot_id"] == now["boot_id"]:
                step = max(0.0, now["boot"] - before["boot"])
            else:
                away = now["wall"] - before["wall"]
                # At least the time this start has run has passed for sure.
                step = away if now["boot"] <= away <= LONGEST_OFF else max(0.0, now["boot"])
        for record in list(self.state["items"].values()) + self.state["trashed"]:
            record["age"] += step
        self.state["tick"] = now

    # What is in the folder.

    def scan(self, folder):
        old = self.state["items"]
        items = {}
        device = os.fstat(folder).st_dev
        for name in sorted(names(folder)):
            if name in IGNORED or name.startswith(ADDING):
                continue
            info = look(folder, name)
            if info is None or info.st_dev != device:
                continue
            mark = read_mark(inside(folder, name))
            record = old.get(mark) if mark else None
            if record and (record["dev"], record["ino"]) == (info.st_dev, info.st_ino) and mark not in items:
                record["name"] = name
                items[mark] = record
                continue
            key = f"i:{info.st_dev}:{info.st_ino}"
            record = old.get(key)
            if record and record["name"] == name and record["ctime"] == info.st_ctime_ns:
                items[key] = record
                continue
            # New here (a copy of an item, or one brought back from the
            # Trash, arrives again and gets its full time).
            if mark:
                self.state["trashed"] = [t for t in self.state["trashed"] if t["key"] != mark]
            fresh = uuid.uuid4().hex
            if write_mark(inside(folder, name), fresh):
                key = fresh
            info = look(folder, name)
            items[key] = {"dev": info.st_dev, "ino": info.st_ino, "name": name, "ctime": info.st_ctime_ns, "age": 0.0, "copy": None, "print": None}
        self.state["items"] = items

    def left(self, record):
        return max(0, int(self.days * DAY - record["age"]))

    # To the Trash.

    def to_trash(self, folder, path, key, remember):
        record = self.state["items"][key]
        name = record["name"]
        info = look(folder, name)
        if info is None or (info.st_dev, info.st_ino) != (record["dev"], record["ino"]):
            return False
        files = os.path.join(self.trash, "files")
        infos = os.path.join(self.trash, "info")
        for needed in (files, infos):
            os.makedirs(needed, mode=0o700, exist_ok=True)
        original = os.path.join(path, name)
        date = time.strftime("%Y-%m-%dT%H:%M:%S", time.localtime(wall_clock()))
        with directory(files, follow=True) as target, directory(infos, follow=True) as records:
            if os.fstat(target).st_dev != info.st_dev:
                return False
            number = 1
            while True:
                stem, extension = os.path.splitext(name)
                chosen = name if number == 1 else f"{stem} {number}{extension}"
                number += 1
                if look(target, chosen) is not None:
                    continue
                try:
                    handle = os.open(chosen + ".trashinfo", os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_CLOEXEC, 0o600, dir_fd=records)
                    break
                except FileExistsError:
                    continue
            with os.fdopen(handle, "w", encoding="utf-8") as stream:
                stream.write(f"[Trash Info]\nPath={urllib.parse.quote(os.fsencode(original))}\nDeletionDate={date}\n")
            try:
                rename_noreplace(folder, name, target, chosen)
            except OSError:
                os.unlink(chosen + ".trashinfo", dir_fd=records)
                return False
            moved = look(target, chosen)
            del self.state["items"][key]
            if remember:
                self.state["trashed"].append({"key": key, "dev": moved.st_dev, "ino": moved.st_ino, "ctime": moved.st_ctime_ns, "name": chosen,
                                              "date": date, "original": original, "age": 0.0})
            self.save()
        return True

    def trash_record_holds(self, record, target, records):
        """Whether the item is still in the Trash exactly as it was put there."""
        info = look(target, record["name"])
        if info is None or (info.st_dev, info.st_ino) != (record["dev"], record["ino"]):
            return False
        if record["key"].startswith("i:"):
            if info.st_ctime_ns != record["ctime"]:
                return False
        elif read_mark(inside(target, record["name"])) != record["key"]:
            return False
        try:
            handle = os.open(record["name"] + ".trashinfo", os.O_RDONLY | os.O_NOFOLLOW | os.O_CLOEXEC, dir_fd=records)
            with os.fdopen(handle, encoding="utf-8") as stream:
                lines = dict(line.rstrip("\n").split("=", 1) for line in stream if "=" in line)
        except (OSError, UnicodeDecodeError):
            return False
        original = os.fsdecode(urllib.parse.unquote_to_bytes(lines.get("Path", "")))
        return original == record["original"] and lines.get("DeletionDate") == record["date"]

    def clean_trash(self, held):
        deleted = []
        if not self.cleanup:
            # Turned off: what is in the Trash now stays for good.
            self.state["trashed"] = []
            return deleted
        files = os.path.join(self.trash, "files")
        infos = os.path.join(self.trash, "info")
        if not (os.path.isdir(files) and os.path.isdir(infos)):
            self.state["trashed"] = []
            return deleted
        kept = []
        with directory(files, follow=True) as target, directory(infos, follow=True) as records:
            for record in self.state["trashed"]:
                if os.sep in record["name"] or record["name"] in ("", ".", "..") or not self.trash_record_holds(record, target, records):
                    # Restored, emptied or changed: no longer ours to delete.
                    continue
                full = os.path.join(files, record["name"])
                if record["age"] < TRASH_AGE or in_use(target, record["name"], os.path.realpath(full), held):
                    kept.append(record)
                    continue
                try:
                    delete_tree(target, record["name"], full)
                except (OSError, Refused):
                    kept.append(record)
                    continue
                with contextlib.suppress(FileNotFoundError):
                    os.unlink(record["name"] + ".trashinfo", dir_fd=records)
                deleted.append(record["name"])
        self.state["trashed"] = kept
        return deleted

    # Commands.

    def folder(self):
        with self.session() as (_, path):
            return {"folder": path}

    def sync(self):
        return self.folder()

    def run(self):
        with self.session() as (folder, path):
            held = open_things()
            now = wall_clock()
            moved, waiting = [], []
            for key, record in list(self.state["items"].items()):
                if self.left(record) > 0:
                    continue
                name = record["name"]
                if in_use(folder, name, os.path.join(path, name), held) or changed_recently(folder, name, now):
                    waiting.append(name)
                    continue
                if self.to_trash(folder, path, key, self.cleanup):
                    moved.append(name)
                else:
                    waiting.append(name)
            deleted = self.clean_trash(held)
            return {"folder": path, "trashed": moved, "waiting": waiting, "deleted": deleted}

    def list(self):
        with self.session() as (_, path):
            items = [{"name": r["name"], "path": os.path.join(path, r["name"]), "secondsLeft": self.left(r), "copyId": r["copy"]}
                     for r in self.state["items"].values()]
            return {"folder": path, "days": self.days, "trashCleanup": self.cleanup, "items": sorted(items, key=lambda i: i["name"])}

    def add(self, sources):
        added, failed = [], []
        with self.session() as (folder, path):
            for source in sources:
                source = os.path.abspath(source)
                parent_path, name = os.path.split(source.rstrip("/") or "/")
                try:
                    real = os.path.join(os.path.realpath(parent_path), name)
                    if not name or real == path or path.startswith(real + "/"):
                        raise Refused("This folder holds Temporary itself.")
                    partial = ADDING + uuid.uuid4().hex
                    with directory(os.path.dirname(real), follow=True) as parent:
                        try:
                            copy_item(parent, name, folder, partial)
                            chosen = unique(folder, name)
                            rename_noreplace(folder, partial, folder, chosen)
                        except (OSError, Refused):
                            if look(folder, partial) is not None:
                                delete_tree(folder, partial, os.path.join(path, partial))
                            raise
                    self.scan(folder)
                    record = next(r for r in self.state["items"].values() if r["name"] == chosen)
                    record["copy"] = uuid.uuid4().hex
                    record["print"] = fingerprint(folder, chosen)
                    self.save()
                    added.append({"id": record["copy"], "source": source, "path": os.path.join(path, chosen)})
                except Refused as error:
                    failed.append({"source": source, "error": str(error)})
                except OSError as error:
                    text = "There is not enough free space." if error.errno == errno.ENOSPC else "It could not be copied. Check that you can open it."
                    failed.append({"source": source, "error": text})
        return {"added": added, "failed": failed}

    def remove(self, ids):
        results = []
        with self.session() as (folder, path):
            held = open_things()
            for wanted in ids:
                key = next((k for k, r in self.state["items"].items() if wanted and r["copy"] == wanted), None)
                if key is None:
                    # Kept, moved away or already in the Trash: not touched.
                    results.append({"id": wanted, "result": "gone"})
                    continue
                name = self.state["items"][key]["name"]
                full = os.path.join(path, name)
                if in_use(folder, name, full, held):
                    result = "busy"
                elif fingerprint(folder, name) != self.state["items"][key]["print"]:
                    # Changed since it was copied: it may be the only version
                    # of that work, so it goes to the Trash and stays there.
                    result = "trashed" if self.to_trash(folder, path, key, False) else "busy"
                else:
                    try:
                        delete_tree(folder, name, full)
                        del self.state["items"][key]
                        result = "removed"
                    except (OSError, Refused):
                        result = "busy"
                results.append({"id": wanted, "result": result})
        return {"results": results}

    def keep(self, paths):
        kept, failed = [], []
        with self.session() as (folder, path):
            documents = os.path.realpath(documents_dir())
            if documents == path or documents.startswith(path + "/"):
                documents = os.path.join(home(), "Documents")
            os.makedirs(documents, exist_ok=True)
            with directory(documents, follow=True) as target:
                for source in paths:
                    source = os.path.abspath(source)
                    parent_path, name = os.path.split(source.rstrip("/"))
                    key = next((k for k, r in self.state["items"].items() if r["name"] == name), None)
                    if os.path.realpath(parent_path) != path or key is None:
                        failed.append({"source": source, "error": "It is not in Temporary."})
                        continue
                    chosen = unique(target, name)
                    try:
                        rename_noreplace(folder, name, target, chosen)
                    except OSError:
                        failed.append({"source": source, "error": "It could not be moved to Documents."})
                        continue
                    with contextlib.suppress(OSError):
                        os.removexattr(os.path.join(documents, chosen), ITEM_MARK, follow_symlinks=False)
                    del self.state["items"][key]
                    kept.append({"source": source, "path": os.path.join(documents, chosen)})
        return {"kept": kept, "failed": failed}

    def settings(self, days=None, cleanup=None):
        with self.session():
            if days is not None:
                self.days = days
            if cleanup is not None:
                self.cleanup = cleanup
                if not cleanup:
                    self.state["trashed"] = []
            if days is not None or cleanup is not None:
                self.write_settings()
            return {"days": self.days, "trashCleanup": self.cleanup}


def main(arguments=None):
    parser = argparse.ArgumentParser(prog=APP, description="The Temporary folder.")
    commands = parser.add_subparsers(dest="command", required=True)
    for name in ("folder", "sync", "run", "list"):
        commands.add_parser(name)
    for name, metavar in (("add", "FILE"), ("remove", "ID"), ("keep", "PATH")):
        commands.add_parser(name).add_argument("values", nargs="+", metavar=metavar)
    settings = commands.add_parser("settings")
    settings.add_argument("--days", type=int, choices=DAY_CHOICES)
    settings.add_argument("--trash-cleanup", choices=("on", "off"))
    options = parser.parse_args(arguments)
    if os.geteuid() == 0:
        print(json.dumps({"error": "Temporary belongs to a person, not to the administrator."}))
        return 1
    engine = Engine()
    try:
        if options.command in ("add", "remove", "keep"):
            result = getattr(engine, options.command)(options.values)
        elif options.command == "settings":
            cleanup = None if options.trash_cleanup is None else options.trash_cleanup == "on"
            result = engine.settings(options.days, cleanup)
        else:
            result = getattr(engine, options.command)()
    except Refused as error:
        print(json.dumps({"error": str(error)}))
        return 1
    except OSError:
        print(json.dumps({"error": "Temporary could not be read. Check that your disk has free space."}))
        return 1
    print(json.dumps(result))
    return 1 if result.get("failed") else 0


if __name__ == "__main__":
    sys.exit(main())
