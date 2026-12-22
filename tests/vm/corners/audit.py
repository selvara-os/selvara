#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Corner audit of the shell's surfaces in the test VM (Nightly 2.2).

Opens each popup, menu and window of the list below with real input over a
plain light and a plain dark wallpaper, and runs corners.py on the picture:
the four corners outside the rounded shape must be the wallpaper's colour
(0 wrong pixels). Saves the 200% crops, marked where wrong, in GRID.

Needs the dev VM running (DEVVM_INSTANCE, DEVVM_VM_DIR set as for devvm.sh)
and /tmp/ui-test/extents.py in the guest.
Usage: audit.py GRID_DIR [NAME_FILTER]
"""

import os
import subprocess
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
DEVVM = os.path.join(HERE, "..", "..", "..", "build", "devvm", "devvm.sh")
SESSION = 'export XDG_RUNTIME_DIR=/run/user/$(id -u) WAYLAND_DISPLAY=wayland-0 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/$(id -u)/bus;'
WALLPAPERS = {"light": (232, 232, 236), "dark": (44, 44, 50)}

# name, the steps that open it, the steps that close it, its radius.
# Steps: ("name", ROLE, PREFIX) click a node of the top bar by its name; ("guest", COMMAND);
# ("xy", X, Y) click; ("rxy", X, Y) right click; ("key", KEYS); ("wait", S).
TARGETS = [
    ("system-menu", [("name", "button", "SelvaraOS menu")], [("key", "esc")], 12),
    ("app-menu", [("name", "button", "Application menu of")], [("key", "esc")], 10),
    ("window-menu", [("name", "button", "Window")], [("key", "esc")], 10),
    ("help-menu", [("name", "button", "Help")], [("key", "esc")], 10),
    ("control-center", [("name", "button", "Control Center")], [("key", "esc")], 12),
    ("network-panel", [("name", "button", "Network")], [("key", "esc")], 12),
    ("sound-panel", [("name", "button", "Sound")], [("key", "esc")], 12),
    ("clipboard", [("key", "meta_l-v"), ("wait", 1.5)], [("key", "esc")], 12),
    ("dock-menu", [("rxy", 757, 1026)], [("key", "esc")], 10),
    ("window-files", [("xy", 757, 1026), ("wait", 12), ("xy", 1500, 800)], [("guest", "pkill -x dolphin; true"), ("wait", 2)], 12),
    ("window-store", [("xy", 909, 1026), ("wait", 12), ("xy", 1500, 800)], [("guest", "pkill -x selvara-store; true"), ("wait", 2)], 12),
    ("window-settings", [("xy", 985, 1026), ("wait", 12), ("xy", 1500, 800)], [("guest", "pkill -x selvara-settings; true"), ("wait", 2)], 12),
]


def devvm(*args, check=True):
    return subprocess.run([DEVVM, *args], capture_output=True, text=True, check=check)


def guest(command):
    return devvm("ssh", SESSION + " " + command, check=False).stdout


def extents():
    rows = []
    for line in guest("python3 -I /tmp/ui-test/extents.py '*'").splitlines():
        part = line.split("\t")
        if len(part) == 6:
            rows.append((part[0], part[1], *[int(v) for v in part[2:]]))
    return rows


def step(op):
    kind = op[0]
    if kind == "name":
        found = [r for r in extents() if r[0] == op[1] and r[1].startswith(op[2])]
        if not found:
            raise RuntimeError(f"no {op[1]} {op[2]}")
        r = found[-1]
        devvm("pointer", str(r[2] + r[4] // 2), str(r[3] + r[5] // 2))
        time.sleep(0.3)
        devvm("click")
    elif kind in ("xy", "rxy"):
        devvm("pointer", str(op[1]), str(op[2]))
        time.sleep(0.4)
        devvm("click", *(["right"] if kind == "rxy" else []))
    elif kind == "key":
        devvm("key", op[1])
    elif kind == "guest":
        guest(op[1])
    elif kind == "wait":
        time.sleep(op[1])
    time.sleep(1.2)


def wallpaper(name, rgb, work):
    from PIL import Image

    path = os.path.join(work, f"wall-{name}.png")
    Image.new("RGB", (1920, 1080), rgb).save(path)
    with open(path, "rb") as source:
        subprocess.run([DEVVM, "ssh", f"cat > /tmp/wall-{name}.png"], stdin=source, check=True, capture_output=True)
    guest(f"kwriteconfig6 --file selvararc --group Wallpaper --key MatchTheme false; kwriteconfig6 --file selvararc --group Wallpaper --key Image /tmp/wall-{name}.png")
    # The shell reads the setting at start.
    guest("systemctl --user restart selvara-shell")
    time.sleep(16)


APP_MENUS = ("app-menu", "window-menu", "help-menu")


def main(argv):
    grid = os.path.abspath(argv[1])
    only = argv[2] if len(argv) > 2 else ""
    work = os.path.join(grid, "..", "work")
    os.makedirs(grid, exist_ok=True)
    os.makedirs(work, exist_ok=True)
    total_bad = 0
    lines = []
    # No window may be in the way of a popup's corners.
    guest("pkill -x selvara-store; pkill -x dolphin; true")
    for wname, rgb in WALLPAPERS.items():
        wallpaper(wname, rgb, work)
        for name, opening, closing, radius in TARGETS:
            if only and only not in name:
                continue
            label = f"{name}-{wname}"
            shot = os.path.join(work, f"{label}.png")
            reference = "color:%d,%d,%d" % rgb
            try:
                if name in APP_MENUS:
                    # The application's menus need a window in front: Files
                    # is opened, and the picture without the menu is the
                    # reference.
                    step(("xy", 757, 1026))
                    step(("wait", 12))
                    reference = os.path.join(work, f"{label}-closed.png")
                    devvm("screenshot", reference)
                for op in opening:
                    step(op)
                devvm("screenshot", shot)
            except Exception as error:  # noqa: BLE001
                lines.append(f"{label} ERROR {error}")
                total_bad += 1
                continue
            finally:
                for op in closing:
                    step(op)
                if name in APP_MENUS:
                    guest("pkill -x dolphin; true")
                    time.sleep(2)
            result = subprocess.run(
                [sys.executable, "-I", os.path.join(HERE, "corners.py"), reference, shot, str(radius), label, grid, "0", "46", "1920", "975"],
                capture_output=True, text=True, check=False,
                env={**os.environ, "CORNER_SHAPE": "90" if wname == "light" else "40", "CORNER_WRONG": "60" if wname == "light" else "45"})
            line = result.stdout.strip() or result.stderr.strip()
            lines.append(line)
            print(line, flush=True)
            if result.returncode != 0:
                total_bad += 1
    with open(os.path.join(grid, "result.txt"), "w") as out:
        out.write("\n".join(lines) + f"\nfailing: {total_bad}\n")
    print(f"failing: {total_bad}")
    return 0 if total_bad == 0 else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv))
