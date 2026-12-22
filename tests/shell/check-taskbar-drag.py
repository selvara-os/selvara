#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Static check of the taskbar's drag and edge-change rules.

A running application's icon dragged out of the bar must never leave an
invisible slot (the Beta 1 video of 20 December): only a pinned application
that is not running is removed by pulling it out, and an icon that the model
keeps after its removal comes back. A change of the bar's edge hides the
surface, changes it and shows it again (docs/design/dock-return.md).
"""

import re
import sys
from pathlib import Path

QML = Path(__file__).resolve().parents[2] / "packages/distro-shell/src/qml"
task = (QML / "DockTask.qml").read_text()
dock = (QML / "Dock.qml").read_text()
problems = []


def need(ok, message):
    if not ok:
        problems.append(message)


m = re.search(r"readonly property bool pulledOut:\s*([^\n]+)", task)
need(m and "pinned" in m.group(1) and "!running" in m.group(1), "pulledOut must need a pinned application that is not running")
need(re.search(r"Timer\s*\{\s*id:\s*unstick\b[^}]*task\.removing\s*=\s*false", task, re.S), "an icon the model keeps after removal must come back (unstick timer)")
need("unstick.restart()" in task, "onGoneChanged must start the unstick timer")
need(re.search(r"onWantedEdgeChanged:\s*moveToEdge\(\)", dock), "the edge must change through moveToEdge")
need(re.search(r"visible = Qt\.binding\(\(\) => ScreenGuard\.available && !dock\.placing\)", dock), "the surface must hide while it is moved (placing)")
need("readonly property string edge" not in dock, "edge must not follow the setting directly")
for name, text in (("DockTask.qml", task), ("Dock.qml", dock)):
    need(text.count("{") == text.count("}"), f"{name}: braces do not balance")

for problem in problems:
    print("FAIL:", problem)
sys.exit(1 if problems else 0)
