#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Desktop widgets resize from their corner, with the pointer, and do not
move while doing it. Every kind of widget is checked through the layout the
shell saves.

Runs inside a private test session (never on the desktop's own socket):

  STEP="python3 tests/vm/test-widget-resize.py /path/to/selvara-shell" \
      tests/perf/shell-isolated.sh OUT /path/to/selvara-shell

With WINDOW_GRAB set and the grab plugin loaded into the shell, pictures can
be taken between the steps by SHOTS=command, run as "command NAME".
"""

import configparser
import importlib.util
import json
import os
import signal
import subprocess
import sys
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.dont_write_bytecode = True
spec = importlib.util.spec_from_file_location("dockdrag", HERE / "dock-drag.py")
dockdrag = importlib.util.module_from_spec(spec)
spec.loader.exec_module(dockdrag)

CELL = 40
EDGE = int(os.environ.get("WIDGET_EDGE", "16"))
SCREEN = os.environ.get("WIDGET_SCREEN", "Virtual-0")
# kind: size to start with and the cells to drag the corner by.
KINDS = {
    "worldclock": (5, 4), "calendar": (6, 8), "timer": (5, 4), "stopwatch": (5, 4),
    "system": (5, 5), "batteries": (6, 4), "disk": (6, 4), "photos": (7, 6),
    "calculator": (5, 8), "music": (8, 3), "visualizer": (8, 3), "notes": (6, 5),
    "weather": (6, 3),
}
GROW = (2, 1)


def config_path():
    return Path(os.environ["XDG_CONFIG_HOME"]) / "selvara-shellrc"


def saved():
    parser = configparser.ConfigParser(interpolation=None, strict=False)
    parser.optionxform = str
    parser.read(config_path())
    return {w["type"]: w for w in json.loads(parser["Widgets"]["Layout_" + SCREEN])}


def seed(kinds):
    widgets = []
    for i, kind in enumerate(kinds):
        columns, rows = KINDS[kind]
        widgets.append({"id": kind + "-test", "type": kind, "column": 1 + 11 * (i % 4),
                        "row": 0 if i < 4 else 12, "columns": columns, "rows": rows, "settings": {}})
    config_path().write_text("[Widgets]\nLayout_%s=%s\n" % (SCREEN, json.dumps(widgets, separators=(",", ":"))))
    return {w["type"]: w for w in widgets}


def shot(name):
    if os.environ.get("SHOTS"):
        subprocess.run([os.environ["SHOTS"], name], check=False)


def main():
    binary = sys.argv[1]
    pointer = dockdrag.Pointer()
    shell = int(os.environ["SHELL_PID"])
    failures = []
    names = [k for k in KINDS if k in os.environ.get("WIDGET_KINDS", " ".join(KINDS)).split()]
    process = None
    for batch in range(0, len(names), 8):
        group = names[batch:batch + 8]
        try:
            os.kill(shell, signal.SIGTERM)
        except ProcessLookupError:
            pass
        if process:
            process.wait(10)
        time.sleep(1.5)
        before = seed(group)
        process = subprocess.Popen([binary], stdout=open(os.environ.get("OUT_DIR_STEP", ".") + "/resize-shell.log", "a"),
                                   stderr=subprocess.STDOUT)
        shell = process.pid
        time.sleep(float(os.environ.get("SETTLE_RESIZE", "8")))
        shot("resize-%d-before" % batch)
        for kind in group:
            w = before[kind]
            x = EDGE + (w["column"] + w["columns"]) * CELL - 9
            y = EDGE + (w["row"] + w["rows"]) * CELL - 9
            pointer.move(x, y)
            time.sleep(0.5)
            pointer.button(1)
            time.sleep(0.15)
            steps = 20
            for i in range(1, steps + 1):
                pointer.move(x + GROW[0] * CELL * i / steps, y + GROW[1] * CELL * i / steps)
                time.sleep(0.02)
            time.sleep(0.3)
            if kind == group[0]:
                shot("resize-%d-dragging" % batch)
            pointer.button(0)
            time.sleep(0.8)
            now = saved().get(kind)
            moved = (now["column"], now["row"]) != (w["column"], w["row"])
            grew = (now["columns"], now["rows"]) == (w["columns"] + GROW[0], w["rows"] + GROW[1])
            result = "ok" if grew and not moved else "FAIL"
            print("%-11s %s  place %d,%d -> %d,%d  size %dx%d -> %dx%d" % (
                kind, result, w["column"], w["row"], now["column"], now["row"],
                w["columns"], w["rows"], now["columns"], now["rows"]), flush=True)
            if result != "ok":
                failures.append(kind)
            # Off the cards, so the next one starts from rest.
            pointer.move(900, 980)
            time.sleep(0.2)
        pointer.move(900, 980)
        time.sleep(1)
        shot("resize-%d-after" % batch)
    if process:
        process.terminate()
    print("widget resize: %s" % ("FAILED " + " ".join(failures) if failures else "ok, %d kinds" % len(names)))
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
