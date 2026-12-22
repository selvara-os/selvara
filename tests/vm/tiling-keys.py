#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Run in the session by tests/vm/test-tiling.sh (argument: the system id).

Every key of tiled windows is registered with the global shortcuts server
at its default and belongs to that action only: getGlobalShortcutsByKey
returns exactly one action for it. Prints one line per key and a summary.
"""

import json
import subprocess
import sys

ID = sys.argv[1]
META, SHIFT, CTRL, ALT = 0x10000000, 0x02000000, 0x04000000, 0x08000000
H, J, K, L, F, T = (ord(c) for c in "HJKLFT")
KEYS = [
    (f"{ID}-shell", "toggle_tiled_windows", META | SHIFT | T),
    ("kwin", f"{ID}-tiling-focus-left", META | CTRL | H),
    ("kwin", f"{ID}-tiling-focus-right", META | CTRL | L),
    ("kwin", f"{ID}-tiling-focus-up", META | CTRL | K),
    ("kwin", f"{ID}-tiling-focus-down", META | CTRL | J),
    ("kwin", f"{ID}-tiling-move-left", META | CTRL | SHIFT | H),
    ("kwin", f"{ID}-tiling-move-right", META | CTRL | SHIFT | L),
    ("kwin", f"{ID}-tiling-move-up", META | CTRL | SHIFT | K),
    ("kwin", f"{ID}-tiling-move-down", META | CTRL | SHIFT | J),
    ("kwin", f"{ID}-tiling-side-left", META | SHIFT | H),
    ("kwin", f"{ID}-tiling-side-right", META | SHIFT | L),
    ("kwin", f"{ID}-tiling-side-top", META | SHIFT | K),
    ("kwin", f"{ID}-tiling-side-bottom", META | SHIFT | J),
    ("kwin", f"{ID}-tiling-narrower", META | CTRL | ALT | H),
    ("kwin", f"{ID}-tiling-wider", META | CTRL | ALT | L),
    ("kwin", f"{ID}-tiling-shorter", META | CTRL | ALT | K),
    ("kwin", f"{ID}-tiling-taller", META | CTRL | ALT | J),
    ("kwin", f"{ID}-tiling-float", META | SHIFT | F),
]


def busctl(*args):
    return subprocess.run(["busctl", "--user", "--json=short", "call", "org.kde.kglobalaccel", "/kglobalaccel",
                           "org.kde.KGlobalAccel", *args], capture_output=True, text=True, check=False)


bad = 0
for component, action, key in KEYS:
    current = busctl("shortcut", "as", "4", component, action, "", "")
    owners = busctl("getGlobalShortcutsByKey", "i", str(key))
    if current.returncode != 0 or owners.returncode != 0:
        print(f"{action}: no answer: {current.stderr.strip()} {owners.stderr.strip()}")
        bad += 1
        continue

    keys = json.loads(current.stdout)["data"][0]
    infos = json.loads(owners.stdout)["data"][0]
    names = [f"{info[2]}/{info[4]}" for info in infos]
    ok = keys[:1] == [key] and len(infos) == 1
    print(f"{'ok' if ok else 'BAD'} {action}: registered {keys}, owners {names}")
    bad += 0 if ok else 1
print("all keys registered once" if bad == 0 else f"{bad} keys wrong")
