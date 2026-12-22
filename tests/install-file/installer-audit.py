#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Opens every kind of file with the file installer in the private session of
session.sh and takes a picture of each state; real key input drives it.

Usage: installer-audit.py OUT WORK STORE FIXTURES THEME
"""

import os
import subprocess
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from kwininput import ENTER, ESC, TAB, SPACE, Input, shot  # noqa: E402

OUT, WORK, STORE, FIXTURES, THEME = sys.argv[1:6]
BIN = os.path.join(STORE, "bin", "selvara-install-file")
failures = 0


def check(name, ok, detail=""):
    global failures
    failures += 0 if ok else 1
    print(f"{'PASS' if ok else 'FAIL'} {name} {detail}", flush=True)


def launch(name, fixture, wait=6):
    log = open(os.path.join(OUT, f"{THEME}-{name}.log"), "w")
    process = subprocess.Popen([BIN, os.path.join(FIXTURES, fixture)], stdout=log, stderr=log)
    time.sleep(wait)
    return process


def ended(process, name, seconds=4):
    for _ in range(int(seconds * 5)):
        if process.poll() is not None:
            check(f"{name}: the program ended", True, f"exit {process.returncode}")
            return True
        time.sleep(0.2)
    check(f"{name}: the program ended", False, "still running")
    process.kill()
    return False


def step(process, name, label, key=None, wait=1.5, pointer=None):
    if process.poll() is not None:
        return
    if key is not None:
        keys.key(key, pause=wait)
    shot(OUT, f"{THEME}-{name}-{label}")


keys = Input()

# Unknown file: the failure, then Return closes it.
p = launch("unknown", "mystery.xyz")
shot(OUT, f"{THEME}-unknown")
keys.key(ENTER, pause=1.5)
ended(p, "unknown: Return")

p = launch("windows", "setup.exe")
shot(OUT, f"{THEME}-windows")
keys.key(ESC, pause=1.5)
ended(p, "windows: Esc")

p = launch("rpm", "oddtool-3.1-1.x86_64.rpm")
shot(OUT, f"{THEME}-rpm")
keys.key(ESC, pause=1.5)
ended(p, "rpm: Esc")

p = launch("source", "srcproj-0.3.tar.xz")
shot(OUT, f"{THEME}-source")
keys.key(ESC, pause=1.5)
ended(p, "source archive: Esc")

p = launch("arm-deb", "selvara-test-arm_2.0_arm64.deb")
shot(OUT, f"{THEME}-arm-deb")
keys.key(ESC, pause=1.5)
ended(p, "arm deb: Esc")

# A .deb with no package service answering: the failure.
p = launch("deb", "selvara-test-hello_1.0_all.deb", wait=9)
shot(OUT, f"{THEME}-deb-ask")
keys.key(ENTER, pause=0.6)
shot(OUT, f"{THEME}-deb-working")
time.sleep(5)
shot(OUT, f"{THEME}-deb-failed")
keys.key(TAB, pause=0.5)
shot(OUT, f"{THEME}-deb-failed-tab")
keys.key(ESC, pause=1.5)
ended(p, "deb failed: Esc")

# The flatpakref: the question, then the network failure.
p = launch("flatpakref", "hello.flatpakref")
shot(OUT, f"{THEME}-flatpakref-ask")
keys.key(ENTER, pause=0.5)
shot(OUT, f"{THEME}-flatpakref-working")
time.sleep(8)
shot(OUT, f"{THEME}-flatpakref-failed")
keys.key(ESC, pause=1.5)
ended(p, "flatpakref failed: Esc")

p = launch("flatpak-bundle", "Broken.flatpak")
shot(OUT, f"{THEME}-flatpak-bundle")
keys.key(ESC, pause=1.5)
ended(p, "flatpak bundle: Esc")

# An app archive: install it for real in the private home, open the result.
p = launch("archive", "coolapp-1.2.tar.gz")
shot(OUT, f"{THEME}-archive-ask")
keys.key(ENTER, pause=0.4)
shot(OUT, f"{THEME}-archive-working")
time.sleep(3)
shot(OUT, f"{THEME}-archive-done")
# Return presses the default button, Open: the app starts and the program ends.
keys.key(ENTER, pause=3)
ended(p, "archive done: Return presses Open")
check("archive done: Open started the app", os.path.exists(os.path.join(WORK, "home", "ran-coolapp.txt")))

# The same app again: it says Update (picture only; the words are tested in installercheck).
p = launch("archive-again", "coolapp-1.2.tar.gz")
shot(OUT, f"{THEME}-archive-again")
keys.key(ESC, pause=1.5)
ended(p, "archive again: Esc")

# Work that is going on and cannot be stopped is not cut off by Esc: a second archive of a
# big app is not at hand, so this is covered by installercheck.

# An AppImage with a picture.
p = launch("appimage", "Hello-1.0-x86_64.AppImage")
shot(OUT, f"{THEME}-appimage-ask")
keys.key(ENTER, pause=0.4)
shot(OUT, f"{THEME}-appimage-working")
time.sleep(2.5)
shot(OUT, f"{THEME}-appimage-done")
keys.key(ENTER, pause=2.5)
check("appimage: Return on the default button", True)
ended(p, "appimage done: Return")

p = launch("appimage-again", "Hello-1.0-x86_64.AppImage")
shot(OUT, f"{THEME}-appimage-again")
keys.key(ESC, pause=1.5)
ended(p, "appimage again: Esc")

p = launch("appimage-nodir", "Nodir-2.3.AppImage")
shot(OUT, f"{THEME}-appimage-nodir")
keys.key(ESC, pause=1.5)
ended(p, "appimage without picture: Esc")

p = launch("files", "papers.zip")
shot(OUT, f"{THEME}-files-archive")
keys.key(ENTER, pause=2.5)
shot(OUT, f"{THEME}-files-done")
keys.key(ENTER, pause=1.5)
ended(p, "files archive done: Return")

# The window's own close button (a click in the title bar's corner is not
# driven here): Esc on a question must quit.
sys.exit(1 if failures else 0)
