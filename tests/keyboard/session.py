#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Runs inside the private KWin session that run.sh starts.

Clicks the on-screen keyboard and checks what arrives in a text field (a
Wayland one, then an XWayland one), that the field keeps the focus, that no
key stays down, that layouts are followed, and that the keyboard sits above
a taskbar. Pictures go to OUT.

Usage: session.py OUT WIDTH HEIGHT
"""
import os
import signal
import subprocess
import sys
import time
from pathlib import Path

OUT, WIDTH, HEIGHT = Path(sys.argv[1]), int(sys.argv[2]), int(sys.argv[3])
BAR = 64
SCALE = float(os.environ.get("KB_SCALE", "1"))
if SCALE != 1:
    subprocess.run(["kscreen-doctor", f"output.1.scale.{SCALE:g}"], check=True, timeout=20)
    time.sleep(2)
    # From here on: logical pixels, as the pointer and the layout have them.
    WIDTH, HEIGHT = round(WIDTH / SCALE), round(HEIGHT / SCALE)
failures = []

# evdev codes of the keys used here.
ESC, TAB, ENTER, LSHIFT, LCTRL, SPACE, BACKSPACE = 1, 15, 28, 42, 29, 57, 14
ROWS = {
    "it": [
        [(1, 1), (41, 1)] + [(c, 1) for c in range(2, 14)] + [(14, 1.6)],
        [(15, 1.6)] + [(c, 1) for c in range(16, 28)] + [(43, 1)],
        [(c, 1) for c in range(30, 41)] + [(28, 2.0)],
        [(42, 1.8), (86, 1)] + [(c, 1) for c in range(44, 54)] + [(103, 1)],
        [(29, 1.4), (125, 1.4), (56, 1.4), (57, 5.0), (100, 1.4), (105, 1), (108, 1), (106, 1), (0, 1.4)],
    ],
}
ROWS["us"] = [list(row) for row in ROWS["it"]]
ROWS["us"][3].remove((86, 1))
ROWS["us"][4].remove((100, 1.4))


def key_center(layout, code):
    width, height = WIDTH, HEIGHT
    panel_width = min(72 * 15, width - 16)
    panel_x = round((width - panel_width) / 2)
    top = height - BAR - 288 + 8
    for index, row in enumerate(ROWS[layout]):
        unit = (panel_width - 16 - (len(row) - 1) * 4) / sum(span for _, span in row)
        x = panel_x + 8
        for key, span in row:
            if key == code:
                return x + span * unit / 2, top + 8 + index * 52 + 24
            x += span * unit + 4
    raise KeyError(code)


def check(ok, text):
    print(("PASS " if ok else "FAIL ") + text, flush=True)
    if not ok:
        failures.append(text)


def spawn(*command, **env):
    return subprocess.Popen(command, env={**os.environ, **env})


pointer = subprocess.Popen(["harness", "pointer"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)


def point(command):
    pointer.stdin.write(command + "\n")
    pointer.stdin.flush()
    assert pointer.stdout.readline().strip() == "ok"


def click(x, y, hold=0.05):
    point(f"move {x} {y}")
    time.sleep(0.05)
    point("down")
    time.sleep(hold)
    point("up")
    time.sleep(0.15)


def tap(layout, code, hold=0.05):
    click(*key_center(layout, code), hold)


def dbus(method, *args, service="org.selvara.Keyboard", path="/Keyboard", interface="org.selvara.Keyboard"):
    return subprocess.run(["dbus-send", "--session", "--print-reply", f"--dest={service}", path,
                           f"{interface}.{method}", *args], capture_output=True, text=True).stdout


def shot(name):
    time.sleep(1.2)
    subprocess.run(["import", "-display", ":7", "-window", "root", str(OUT / f"{name}.png")], check=True)


def lines(log):
    return log.read_text().splitlines()


def text(log):
    found = [line[5:] for line in lines(log) if line.startswith("text ")]
    return found[-1] if found else ""


def balanced(log):
    down = set()
    for line in lines(log):
        kind, _, rest = line.partition(" ")
        if kind == "P":
            down.add(rest.split()[0])
        elif kind == "R":
            down.discard(rest.split()[0])
    return not down


def run(platform, layout):
    log = OUT / f"field-{platform}.log"
    field = spawn("harness", "field", str(log), QT_QPA_PLATFORM=platform)
    time.sleep(2.5)
    click(WIDTH / 2, (HEIGHT - BAR - 288) / 2)
    check("focus in" in lines(log), f"{platform}: the field has the focus")
    for code in (30, 48, 46):
        tap(layout, code)
    check(text(log) == "abc", f"{platform}: plain letters arrive ({text(log)!r})")
    tap(layout, LSHIFT)
    tap(layout, 30)
    tap(layout, 30)
    check(text(log) == "abcAa", f"{platform}: Shift applies to one key ({text(log)!r})")
    tap(layout, LSHIFT)
    tap(layout, LSHIFT)
    tap(layout, 30)
    tap(layout, 48)
    shot(f"{platform}-shift-locked")
    tap(layout, LSHIFT)
    tap(layout, 30)
    check(text(log) == "abcAaABa", f"{platform}: Shift locks and unlocks ({text(log)!r})")
    tap(layout, BACKSPACE)
    check(text(log) == "abcAaAB", f"{platform}: Backspace ({text(log)!r})")
    tap(layout, LCTRL)
    tap(layout, 30)
    tap(layout, 45)
    check(text(log) == "x", f"{platform}: Ctrl+A selects all, then x replaces ({text(log)!r})")
    if layout == "it":
        tap(layout, 39)
        tap(layout, 100)
        tap(layout, 39)
        check(text(log) == "x\u00f2@", f"{platform}: Italian key and AltGr level ({text(log)!r})")
    before = len(text(log))
    tap(layout, 44, hold=1.4)
    repeated = len(text(log)) - before
    check(repeated >= 5, f"{platform}: a held key repeats ({repeated} times)")
    time.sleep(0.5)
    check(len(text(log)) - before == repeated, f"{platform}: and stops when let go")
    check("focus out" not in lines(log), f"{platform}: the focus never left the field")
    check(balanced(log), f"{platform}: every key pressed was released")

    # Hidden while a key is held and a modifier is locked.
    tap(layout, LSHIFT)
    tap(layout, LSHIFT)
    point("move %f %f" % key_center(layout, 45))
    point("down")
    time.sleep(0.2)
    dbus("Hide")
    time.sleep(1.0)
    count = len(text(log))
    time.sleep(1.0)
    point("up")
    check(len(text(log)) == count, f"{platform}: hiding stops a held key")
    check("false" in dbus("Visible"), f"{platform}: hidden")
    shot(f"{platform}-hidden")
    dbus("Toggle")
    time.sleep(1.0)
    check("true" in dbus("Visible"), f"{platform}: Toggle shows it again")
    tap(layout, 30)
    check(text(log).endswith("a") and balanced(log), f"{platform}: no Shift left over ({text(log)[-3:]!r})")
    field.terminate()
    field.wait()
    time.sleep(0.5)


bar = spawn("harness", "bar", str(BAR))
time.sleep(2)
# Off until the user turns it on: the login entry's command does nothing.
login = subprocess.run(["selvara-keyboard", "--login"], timeout=10)
check(login.returncode == 0 and "true" not in dbus("Visible") and "false" not in dbus("Visible"),
      "at login nothing starts unless it was turned on")
keyboard = spawn("selvara-keyboard", LANGUAGE=os.environ.get("KB_LANGUAGE", "en"))
time.sleep(3.5)
shot("italian")
run("wayland", "it")
run("xcb", "it")
dbus("setLayout", "uint32:1", service="org.kde.keyboard", path="/Layouts", interface="org.kde.KeyboardLayouts")
time.sleep(1.5)
shot("us")
log = OUT / "field-us.log"
field = spawn("harness", "field", str(log), QT_QPA_PLATFORM="wayland")
time.sleep(2.5)
click(WIDTH / 2, (HEIGHT - BAR - 288) / 2)
tap("us", 39)
check(text(log) == ";", f"the layout change is followed ({text(log)!r})")
second = subprocess.run(["selvara-keyboard", "--toggle"], timeout=10)
time.sleep(1)
check(second.returncode == 0 and "false" in dbus("Visible"), "a second start toggles the one that runs")
second = subprocess.run(["selvara-keyboard"], timeout=10)
time.sleep(1)
check("true" in dbus("Visible"), "and without an argument shows it")
tap("us", 0)
time.sleep(1)
check("false" in dbus("Visible"), "the hide key hides it")
subprocess.run(["kwriteconfig6", "--file", "selvararc", "--group", "Keyboard", "--key", "OpenAtLogin", "true"], check=True)
subprocess.run(["selvara-keyboard", "--login"], timeout=10, check=True)
time.sleep(1)
check("true" in dbus("Visible"), "turned on, the login command shows it")
time.sleep(0.2)
# Killed in the middle of a held key: nothing may stay down.
point("move %f %f" % key_center("us", 30))
point("down")
time.sleep(0.3)
keyboard.send_signal(signal.SIGKILL)
keyboard.wait()
time.sleep(0.3)
count = len(text(log))
time.sleep(1.5)
point("up")
check(len(text(log)) == count and balanced(log), "killed while a key is held: nothing stays down")
field.terminate()
bar.terminate()
pointer.stdin.close()
(OUT / "result.txt").write_text("\n".join(failures) + ("\n" if failures else "OK\n"))
