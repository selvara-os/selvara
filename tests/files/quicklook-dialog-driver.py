#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Drives open and save dialogs in the private session of
test-quicklook-dialog.sh: real pointer and key input through KWin's fake input
protocol (spoken directly, no client library), the plugin's log, screenshots.

Usage: quicklook-dialog-driver.py WORK OUT FILES PORTAL_BINARY
"""

import os
import socket
import struct
import subprocess
import sys
import time

WORK, OUT, FILES, PORTAL = sys.argv[1:5]


class Input:
    def __init__(self):
        self.sock = socket.socket(socket.AF_UNIX)
        self.sock.connect(os.path.join(os.environ["XDG_RUNTIME_DIR"], os.environ["WAYLAND_DISPLAY"]))
        self.buffer = b""
        self.send(1, 1, struct.pack("I", 2))  # wl_display.get_registry
        found = {}
        for obj, opcode, body in self.roundtrip(3):
            if obj == 2 and opcode == 0:
                name, length = struct.unpack_from("II", body)
                interface = body[8:8 + length - 1].decode()
                version = struct.unpack_from("I", body, 8 + (length + 3) // 4 * 4)[0]
                found[interface] = (name, version)
        name, version = found["org_kde_kwin_fake_input"]
        self.send(2, 0, struct.pack("I", name) + self.string("org_kde_kwin_fake_input") + struct.pack("II", min(version, 4), 4))
        self.send(4, 0, self.string("test") + self.string("test"))
        self.roundtrip(5)

    @staticmethod
    def string(text):
        data = text.encode() + b"\0"
        return struct.pack("I", len(data)) + data + b"\0" * (-len(data) % 4)

    def send(self, obj, opcode, body):
        self.sock.sendall(struct.pack("II", obj, (8 + len(body)) << 16 | opcode) + body)

    def roundtrip(self, callback):
        self.send(1, 0, struct.pack("I", callback))  # wl_display.sync
        events = []
        while True:
            while len(self.buffer) >= 8:
                obj, word = struct.unpack_from("II", self.buffer)
                size = word >> 16
                if len(self.buffer) < size:
                    break
                body, self.buffer = self.buffer[8:size], self.buffer[size:]
                if obj == 1 and word & 0xFFFF == 0:
                    raise SystemExit(f"wayland error: {body!r}")
                if obj == callback:
                    return events
                events.append((obj, word & 0xFFFF, body))
            self.buffer += self.sock.recv(4096)

    def move(self, x, y):
        self.send(4, 9, struct.pack("ii", x * 256, y * 256))

    def button(self, code, state):
        self.send(4, 2, struct.pack("II", code, state))

    def click(self, x, y):
        self.move(x, y)
        time.sleep(0.15)
        self.button(0x110, 1)
        time.sleep(0.05)
        self.button(0x110, 0)
        time.sleep(0.8)

    def key(self, code, pause=1.2, modifier=None):
        if modifier:
            self.send(4, 10, struct.pack("II", modifier, 1))
        self.send(4, 10, struct.pack("II", code, 1))
        time.sleep(0.04)
        self.send(4, 10, struct.pack("II", code, 0))
        if modifier:
            self.send(4, 10, struct.pack("II", modifier, 0))
        time.sleep(pause)


ESC, ENTER, SPACE, BACKSPACE, CTRL = 1, 28, 57, 14, 29
UP, LEFT, RIGHT, DOWN = 103, 105, 106, 108
KEY_A, KEY_B, KEY_M, KEY_N, ALT = 30, 48, 50, 49, 56
failures = 0


def check(name, ok, detail=""):
    global failures
    failures += 0 if ok else 1
    print(f"{'PASS' if ok else 'FAIL'} {name} {detail}", flush=True)


class Dialog:
    def __init__(self, name, command):
        self.name = name
        self.log = os.path.join(OUT, f"{name}.log")
        self.read = 0
        with open(self.log, "w") as log, open(os.path.join(OUT, f"{name}.result"), "w") as result:
            self.process = subprocess.Popen(command, stdout=result, stderr=log)
        time.sleep(7)

    def events(self):
        """The plugin's lines since the last call."""
        with open(self.log, errors="replace") as log:
            text = log.read()
        new, self.read = text[self.read:], len(text)
        out = []
        for line in new.splitlines():
            if "quicklook.dialog:" in line:
                out.append(line.split("quicklook.dialog:", 1)[1].strip().replace('"', "").replace(FILES + "/", ""))
        return out

    def alive(self):
        return self.process.poll() is None

    def result(self):
        try:
            self.process.wait(10)
        except subprocess.TimeoutExpired:
            self.process.kill()
        # kdialog: 0 chosen, 1 cancelled; a negative number is a crash, also
        # one that happens only while the program ends.
        check(f"{self.name}: the program ended cleanly", self.process.returncode in (0, 1), str(self.process.returncode))
        with open(os.path.join(OUT, f"{self.name}.result")) as result:
            return result.read().strip()


def shot(name):
    with open(os.path.join(OUT, "spectacle.log"), "a") as log:
        subprocess.run(["spectacle", "-b", "-n", "-f", "-o", os.path.join(OUT, f"{name}.png")],
                       stdout=log, stderr=log, timeout=30)


def view_style(style):
    subprocess.run(["kwriteconfig6", "--file", "kdeglobals", "--group", "KFileDialog Settings", "--key", "View Style", style], check=True)


NAMES = ["a-folder", "b-list.txt", "c-notes.txt", "d-picture.png", "e-picture.png"]


def find_file(pointer, dialog):
    """A point on a file in the dialog's view: the dialogs differ in layout,
    so rows of points are tried until a space there opens a look."""
    for y in range(250, 560, 22):
        for x in (560, 640):
            pointer.click(x, y)
            dialog.events()
            pointer.key(SPACE, 2)
            if any(e.startswith("show ") for e in dialog.events()):
                pointer.key(SPACE, 2.5)
                if "closed" in dialog.events():
                    return x, y
            if not dialog.alive():
                return None
    return None


def scenario(pointer, dialog, label):
    """The looks in an open dialog. Returns the file the dialog is left on."""
    time.sleep(1)
    spot = find_file(pointer, dialog)
    check(f"{label}: a file of the view takes a look", spot is not None, str(spot))
    if spot is None:
        return ""
    shot(f"{label}-0-dialog")
    pointer.click(*spot)
    dialog.events()
    pointer.key(SPACE, 3)
    opened = [e for e in dialog.events() if e.startswith("show ")]
    check(f"{label}: space opens the look", len(opened) == 1, str(opened))
    if not opened:
        return ""
    # Start on a file with two after it.
    at = NAMES.index(opened[0][5:])
    shot(f"{label}-1-look")
    for key, step, word in ((RIGHT, 1, "right moves"), (DOWN, 1, "down moves"), (UP, -1, "up moves back")):
        if not 0 <= at + step < len(NAMES):
            step = -step
            key = LEFT if step < 0 else RIGHT
        at += step
        pointer.key(key, 2.5)
        moved = dialog.events()
        check(f"{label}: {word} and the dialog selects", f"selected {NAMES[at]}" in moved, str(moved))
        shot(f"{label}-2-{word.split()[0]}")
    pointer.key(ESC, 2.5)
    closed = dialog.events()
    check(f"{label}: escape closes the look", "closed" in closed, str(closed))
    check(f"{label}: escape left the dialog open", dialog.alive())
    shot(f"{label}-3-after-escape")
    pointer.key(SPACE, 3)
    reopened = dialog.events()
    check(f"{label}: space opens again on the file moved to", f"show {NAMES[at]}" in reopened, str(reopened))
    pointer.key(SPACE, 2.5)
    closed = dialog.events()
    check(f"{label}: space closes the look", "closed" in closed, str(closed))
    check(f"{label}: space left the dialog open", dialog.alive())
    shot(f"{label}-4-after-space")
    return NAMES[at]


def main():
    pointer = Input()
    for style, label in (("Simple", "icons"), ("Detail", "list")):
        view_style(style)
        dialog = Dialog(f"open-{label}", ["kdialog", "--getopenfilename", FILES])
        on = scenario(pointer, dialog, f"open-{label}")
        pointer.key(ENTER, 1)
        chosen = dialog.result()
        check(f"open-{label}: Enter takes the file the look moved to", bool(on) and chosen.endswith("/" + on), chosen)

    # Typing is never taken: type-ahead in the view, then the name field.
    view_style("Simple")
    dialog = Dialog("typing", ["kdialog", "--getopenfilename", FILES])
    spot = find_file(pointer, dialog)
    check("typing: a file of the view takes a look", spot is not None, str(spot))
    pointer.click(*(spot or (620, 330)))
    dialog.events()
    time.sleep(1)
    pointer.key(KEY_M, 0.08)
    pointer.key(KEY_A, 0.08)
    pointer.key(SPACE, 2)
    check("typing: a space in type-ahead opens nothing", not dialog.events())
    shot("typing-1-type-ahead")
    # Alt+N: the dialog's own shortcut to the name field.
    pointer.key(KEY_N, 0.5, ALT)
    pointer.key(KEY_A, 0.2, CTRL)
    for code in (KEY_M, KEY_A, SPACE, KEY_B):
        pointer.key(code, 0.6)
    check("typing: a space in the name field opens nothing", not dialog.events())
    shot("typing-2-name-field")
    pointer.key(ESC, 1)
    check("typing: escape without a look cancels the dialog", dialog.result() == "" and not dialog.alive())

    view_style("Simple")
    # A save dialog: one click on a file moves the focus to the name field,
    # and a space there is still the file's until something is typed.
    dialog = Dialog("save-first-click", ["kdialog", "--getsavefilename", FILES])
    spot = find_file(pointer, dialog)
    check("save: a file of the view takes a look", spot is not None, str(spot))
    pointer.key(ESC, 1)
    dialog.result()
    dialog = Dialog("save-one-click", ["kdialog", "--getsavefilename", FILES])
    pointer.click(*(spot or (620, 330)))
    time.sleep(1)
    dialog.events()
    pointer.key(SPACE, 3)
    opened = [e for e in dialog.events() if e.startswith("show ")]
    check("save: space after one click opens the look", len(opened) == 1, str(opened))
    pointer.key(SPACE, 2.5)
    check("save: space closes it again", "closed" in dialog.events())
    pointer.key(ESC, 1)
    dialog.result()
    # A fresh dialog: click a file, type in the field the focus went to.
    dialog = Dialog("save-typed-name", ["kdialog", "--getsavefilename", FILES])
    pointer.click(*(spot or (620, 330)))
    time.sleep(1)
    dialog.events()
    pointer.key(KEY_M, 0.6)
    pointer.key(SPACE, 2)
    check("save: after typing a name, a space is the name's", not dialog.events())
    pointer.key(ESC, 1)
    dialog.result()

    dialog = Dialog("save", ["kdialog", "--getsavefilename", FILES])
    scenario(pointer, dialog, "save")
    pointer.key(ESC, 1)
    check("save: escape without a look cancels the dialog", dialog.result() == "")

    # The desktop portal's own dialog, as a sandboxed app or Discord gets it.
    with open(os.path.join(OUT, "portal-service.log"), "w") as log:
        portal = subprocess.Popen([PORTAL], stderr=log, stdout=log)
    time.sleep(5)
    call = ["gdbus", "call", "--session", "--timeout", "600", "--dest", "org.freedesktop.impl.portal.desktop.kde",
            "--object-path", "/org/freedesktop/portal/desktop", "--method", "org.freedesktop.impl.portal.FileChooser.OpenFile",
            "/org/freedesktop/portal/desktop/request/test/one", "", "", "Open Files",
            "{'multiple': <true>, 'current_folder': <b'" + FILES + "'>}"]
    request = Dialog("portal-call", call)
    dialog = Dialog.__new__(Dialog)
    dialog.name, dialog.log, dialog.read, dialog.process = "portal-service", os.path.join(OUT, "portal-service.log"), 0, request.process
    on = scenario(pointer, dialog, "portal")
    pointer.key(ENTER, 2)
    answer = request.result()
    check("portal: Enter returns the file the look moved to", bool(on) and on in answer and answer.startswith("(uint32 0"), answer)
    portal.terminate()
    portal.wait(10)
    print(f"done, failures {failures}", flush=True)
    return failures


sys.exit(main())
