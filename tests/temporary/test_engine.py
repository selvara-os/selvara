#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""The Temporary folder's engine, only ever inside a private home made for
each test, with the clocks moved by hand. No session, no bus, no timer.

Usage: python3 -I tests/temporary/test_engine.py
"""

import contextlib
import json
import os
import shutil
import subprocess
import sys
import tempfile
import types
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / "packages/distro-temporary/src/temporary.py"
DAY = 86400


def load():
    text = SOURCE.read_text(encoding="utf-8")
    for token, value in (("@DISTRO_ID@", "selvara"), ("@DISTRO_NAME@", "SelvaraOS"), ("@DISTRO_MAINTAINER@", "Test")):
        text = text.replace(token, value)
    module = types.ModuleType("temporary")
    exec(compile(text, str(SOURCE), "exec"), module.__dict__)
    return module


class Case(unittest.TestCase):
    def setUp(self):
        # In the repository's out/, which holds extended attributes.
        (ROOT / "out").mkdir(exist_ok=True)
        self.base = Path(tempfile.mkdtemp(prefix="temporary-test-", dir=ROOT / "out"))
        self.addCleanup(self.clean)
        self.home = self.base / "home"
        self.home.mkdir()
        self.saved = dict(os.environ)
        for name in ("XDG_STATE_HOME", "XDG_CONFIG_HOME", "XDG_DATA_HOME", "LANGUAGE", "LC_ALL", "LC_MESSAGES"):
            os.environ.pop(name, None)
        os.environ.update(HOME=str(self.home), LANG="en_US.UTF-8")
        self.t = load()
        # The clocks: "passed" is real running time, "date" can be wrong.
        self.passed, self.date_error, self.start, self.boot = 1000.0, 0.0, 0.0, "first"
        real = self.t.time.time
        self.t.boot_clock = lambda: self.passed - self.start
        self.t.wall_clock = lambda: real() + self.passed + self.date_error
        self.t.boot_id = lambda: self.boot
        self.folder = Path(self.engine().folder()["folder"])
        self.trash = self.home / ".local/share/Trash"

    def clean(self):
        os.environ.clear()
        os.environ.update(self.saved)
        # Only the directory this test made.
        assert self.base.parent == ROOT / "out" and self.base.name.startswith("temporary-test-")
        for current, names, _ in os.walk(self.base):
            for name in names:
                path = os.path.join(current, name)
                if not os.path.islink(path):
                    os.chmod(path, 0o700)
        shutil.rmtree(self.base)

    def engine(self):
        return self.t.Engine()

    def later(self, seconds):
        self.passed += seconds

    def restart(self, off):
        self.passed += off
        self.start = self.passed - 60
        self.boot += "x"

    def run_engine(self):
        return self.engine().run()

    def put(self, name, text="words"):
        path = self.folder / name
        path.write_text(text)
        return path

    def in_trash(self):
        files = self.trash / "files"
        return sorted(os.listdir(files)) if files.exists() else []

    def age_to_trash(self, name="a.txt"):
        self.put(name)
        self.run_engine()
        self.later(DAY + 10)
        self.assertEqual(self.run_engine()["trashed"], [name])

    def test_each_item_has_its_own_day(self):
        self.put("early.txt")
        self.run_engine()
        self.later(DAY / 2)
        self.put("late.txt")
        self.run_engine()
        self.later(DAY / 2 + 10)
        self.assertEqual(self.run_engine()["trashed"], ["early.txt"])
        self.assertTrue((self.folder / "late.txt").exists())
        self.assertIn("early.txt", self.in_trash())
        info = (self.trash / "info/early.txt.trashinfo").read_text()
        self.assertIn("Path=", info)

    def test_arrival_not_counted_back(self):
        self.later(5 * DAY)
        self.put("new.txt")
        self.assertEqual(self.run_engine()["trashed"], [])
        self.assertGreater(self.engine().list()["items"][0]["secondsLeft"], DAY - 5)

    def test_purged_after_two_days_only_ours(self):
        # A thing the person put in the Trash, with the same kind of record.
        (self.trash / "files").mkdir(parents=True)
        (self.trash / "info").mkdir()
        (self.trash / "files/mine.txt").write_text("mine")
        (self.trash / "info/mine.txt.trashinfo").write_text("[Trash Info]\nPath=/x/mine.txt\nDeletionDate=2000-01-01T00:00:00\n")
        self.age_to_trash()
        self.later(2 * DAY - 100)
        self.assertEqual(self.run_engine()["deleted"], [])
        self.later(200)
        self.assertEqual(self.run_engine()["deleted"], ["a.txt"])
        self.later(100 * DAY)
        self.run_engine()
        self.assertEqual(self.in_trash(), ["mine.txt"])

    def test_cleanup_off_keeps(self):
        self.engine().settings(cleanup=False)
        self.age_to_trash()
        self.later(9 * DAY)
        self.run_engine()
        self.engine().settings(cleanup=True)
        self.later(9 * DAY)
        self.run_engine()
        self.assertEqual(self.in_trash(), ["a.txt"])

    def test_restored_is_kept_and_starts_again(self):
        self.age_to_trash()
        os.rename(self.trash / "files/a.txt", self.folder / "a.txt")
        os.unlink(self.trash / "info/a.txt.trashinfo")
        self.later(3 * DAY)
        result = self.run_engine()
        self.assertEqual((result["trashed"], result["deleted"]), ([], []))
        self.assertTrue((self.folder / "a.txt").exists())

    def test_restored_elsewhere_and_trashed_again_by_hand(self):
        self.age_to_trash()
        os.rename(self.trash / "files/a.txt", self.home / "a.txt")
        (self.trash / "info/a.txt.trashinfo").unlink()
        os.rename(self.home / "a.txt", self.trash / "files/a.txt")
        (self.trash / "info/a.txt.trashinfo").write_text(f"[Trash Info]\nPath={self.home}/a.txt\nDeletionDate=2030-01-01T00:00:00\n")
        self.later(9 * DAY)
        self.assertEqual(self.run_engine()["deleted"], [])
        self.assertEqual(self.in_trash(), ["a.txt"])

    def test_edit_does_not_reset_trash_expiration(self):
        self.age_to_trash()
        item = self.trash / "files/a.txt"
        item.write_text("edited")
        self.later(2 * DAY + 10)
        self.assertEqual(self.run_engine()["deleted"], ["a.txt"])
        self.assertFalse(item.exists())

    def test_other_file_under_the_same_trash_name(self):
        self.age_to_trash()
        os.rename(self.trash / "files/a.txt", self.home / "moved")
        (self.trash / "files/a.txt").write_text("another")
        self.later(9 * DAY)
        self.assertEqual(self.run_engine()["deleted"], [])
        self.assertEqual((self.trash / "files/a.txt").read_text(), "another")

    def test_links_are_never_followed(self):
        outside = self.home / "Pictures"
        outside.mkdir()
        (outside / "photo").write_text("keep")
        os.symlink(outside, self.folder / "to-pictures")
        inner = self.folder / "box"
        inner.mkdir()
        os.symlink(outside, inner / "also")
        os.symlink(outside / "photo", inner / "one")
        self.run_engine()
        self.later(DAY + 10)
        self.assertEqual(self.run_engine()["trashed"], ["box", "to-pictures"])
        self.later(2 * DAY + 10)
        self.assertEqual(self.run_engine()["deleted"], ["box", "to-pictures"])
        self.assertEqual((outside / "photo").read_text(), "keep")

    def test_open_file_waits(self):
        path = self.put("open.txt")
        self.run_engine()
        self.later(DAY + 10)
        holder = subprocess.Popen([sys.executable, "-c", "import sys,time; f=open(sys.argv[1]); print(1,flush=True); time.sleep(60)", str(path)], stdout=subprocess.PIPE)
        try:
            holder.stdout.readline()
            self.assertEqual(self.run_engine()["waiting"], ["open.txt"])
        finally:
            holder.kill()
            holder.wait()
            holder.stdout.close()
        self.assertEqual(self.run_engine()["trashed"], ["open.txt"])

    def test_folder_being_filled_waits(self):
        (self.folder / "box").mkdir()
        self.run_engine()
        self.later(DAY + 10)
        (self.folder / "box/fresh").write_text("x")
        os.utime(self.folder / "box/fresh", (self.t.wall_clock(), self.t.wall_clock()))
        self.assertEqual(self.run_engine()["waiting"], ["box"])

    def test_date_set_forward_deletes_nothing(self):
        self.put("a.txt")
        self.run_engine()
        self.date_error = 400 * DAY
        self.later(60)
        self.assertEqual(self.run_engine()["trashed"], [])
        self.date_error = -400 * DAY
        self.later(60)
        self.assertEqual(self.run_engine()["trashed"], [])
        self.date_error = 0
        self.later(DAY)
        self.assertEqual(self.run_engine()["trashed"], ["a.txt"])

    def test_wrong_date_across_restarts(self):
        self.put("a.txt")
        self.run_engine()
        self.date_error = 10 * 365 * DAY
        self.restart(60)
        self.assertEqual(self.run_engine()["trashed"], [])
        self.date_error = 0
        self.restart(60)
        self.assertEqual(self.run_engine()["trashed"], [])

    def test_missed_runs_happen_at_next_start(self):
        self.put("a.txt")
        self.run_engine()
        self.restart(3 * DAY)
        self.assertEqual(self.run_engine()["trashed"], ["a.txt"])

    def test_a_foreign_folder_is_never_taken(self):
        shutil.rmtree(self.folder)
        self.folder.mkdir()
        (self.folder / "precious").write_text("mine")
        new = Path(self.engine().folder()["folder"])
        self.assertNotEqual(new, self.folder)
        self.later(30 * DAY)
        self.run_engine()
        self.assertEqual((self.folder / "precious").read_text(), "mine")

    def test_a_copy_of_the_folder_is_not_ours(self):
        self.put("precious")
        self.run_engine()
        copy = self.home / "Temporary 2"
        subprocess.run(["cp", "-a", str(self.folder), str(copy)], check=True)
        # The saved state is lost and the name is taken by something else.
        (self.home / ".local/state/selvara-temporary/state.json").unlink()
        os.rename(self.folder, self.home / "elsewhere")
        self.folder.write_text("a file in the way")
        new = Path(self.engine().folder()["folder"])
        self.assertNotIn(new, (copy, self.folder))
        self.later(30 * DAY)
        self.run_engine()
        self.assertTrue((copy / "precious").exists())

    def test_lost_state_finds_its_own_folder(self):
        self.put("a.txt")
        self.run_engine()
        (self.home / ".local/state/selvara-temporary/state.json").unlink()
        self.assertEqual(Path(self.engine().folder()["folder"]), self.folder)

    def test_folder_replaced_by_a_link(self):
        documents = self.home / "Documents"
        documents.mkdir()
        (documents / "work").write_text("w")
        shutil.rmtree(self.folder)
        os.symlink(documents, self.folder)
        self.later(30 * DAY)
        self.run_engine()
        self.later(30 * DAY)
        self.run_engine()
        self.assertEqual((documents / "work").read_text(), "w")

    def test_lost_state_starts_again(self):
        self.put("a.txt")
        self.run_engine()
        self.later(DAY + 10)
        (self.home / ".local/state/selvara-temporary/state.json").write_text("{ broken")
        self.assertEqual(self.run_engine()["trashed"], [])

    def test_longer_time_and_bad_settings(self):
        self.engine().settings(days=7)
        self.put("a.txt")
        self.run_engine()
        self.later(3 * DAY)
        self.assertEqual(self.run_engine()["trashed"], [])
        (self.home / ".config/selvara-temporaryrc").write_text("[General]\nDays=zero\n")
        self.assertEqual(self.engine().settings(), {"days": 7, "trashCleanup": False})

    def test_read_only_file(self):
        path = self.put("ro.txt")
        path.chmod(0o400)
        self.run_engine()
        self.later(DAY + 10)
        self.assertEqual(self.run_engine()["trashed"], ["ro.txt"])
        self.later(2 * DAY + 10)
        self.assertEqual(self.run_engine()["deleted"], ["ro.txt"])

    def test_keep(self):
        self.put("a.txt")
        result = self.engine().keep([str(self.folder / "a.txt"), str(self.home)])
        self.assertEqual(len(result["kept"]), 1)
        self.assertEqual(len(result["failed"]), 1)
        self.later(9 * DAY)
        self.run_engine()
        self.assertTrue((self.home / "Documents/a.txt").exists())

    def test_add_and_remove_a_copy(self):
        source = self.home / "source"
        (source / "deep").mkdir(parents=True)
        (source / "deep/file").write_text("data")
        os.symlink("/etc", source / "link")
        added = self.engine().add([str(source), str(source), str(self.home), str(self.home / "missing")])
        self.assertEqual([Path(a["path"]).name for a in added["added"]], ["source", "source 2"])
        self.assertEqual(len(added["failed"]), 2)
        self.assertTrue((self.folder / "source/link").is_symlink())
        first, second = (a["id"] for a in added["added"])
        (self.folder / "source 2/deep/file").write_text("edited work")
        results = self.engine().remove([first, second, "nothing", ""])["results"]
        self.assertEqual([r["result"] for r in results], ["removed", "trashed", "gone", "gone"])
        self.assertFalse((self.folder / "source").exists())
        self.assertEqual((source / "deep/file").read_text(), "data")
        self.assertEqual(self.in_trash(), ["source 2"])
        self.later(9 * DAY)
        self.run_engine()
        self.assertEqual(self.in_trash(), ["source 2"])

    def test_remove_leaves_a_kept_copy(self):
        (self.home / "a").write_text("a")
        added = self.engine().add([str(self.home / "a")])["added"][0]
        self.engine().keep([added["path"]])
        self.assertEqual(self.engine().remove([added["id"]])["results"][0]["result"], "gone")
        self.assertTrue((self.home / "Documents/a").exists())

    def test_listing_twice_forgets_nothing(self):
        self.put("a.txt")
        self.run_engine()
        self.later(DAY / 2)
        (self.home / "b").write_text("b")
        self.engine().add([str(self.home / "b"), str(self.home / "b")])
        self.later(DAY / 2 + 10)
        self.assertEqual(self.run_engine()["trashed"], ["a.txt"])

    def test_a_mounted_disk_stops_deletion(self):
        (self.folder / "box/disk").mkdir(parents=True)
        (self.folder / "box/disk/data").write_text("elsewhere")
        self.run_engine()
        self.later(DAY + 10)
        self.run_engine()
        self.later(2 * DAY + 10)
        # As the system would list a disk mounted inside the item.
        self.t.mount_points = lambda: iter([str(self.trash / "files/box/disk")])
        self.assertEqual(self.run_engine()["deleted"], [])
        self.assertEqual((self.trash / "files/box/disk/data").read_text(), "elsewhere")

    def test_command_line(self):
        text = SOURCE.read_text(encoding="utf-8").replace("@DISTRO_ID@", "selvara").replace("@DISTRO_NAME@", "S").replace("@DISTRO_MAINTAINER@", "T")
        program = self.base / "program.py"
        program.write_text(text)
        result = subprocess.run([sys.executable, "-I", str(program), "list"], capture_output=True, text=True, check=True)
        self.assertEqual(json.loads(result.stdout)["folder"], str(self.folder))


if __name__ == "__main__":
    with contextlib.suppress(KeyboardInterrupt):
        unittest.main()
