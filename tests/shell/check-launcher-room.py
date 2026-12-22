#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""The launcher leaves the room the bar takes on screen, not the room the bar
reserves for windows: the two differ, and the launcher then covered the bar."""

import sys
from pathlib import Path

shell = (Path(__file__).resolve().parents[2] / "packages/distro-shell/src/qml/Shell.qml").read_text()
if "dockSpace: shell.dock.footprint" not in shell:
    print("the launcher must take its room from the bar's footprint")
    sys.exit(1)
print("launcher room: ok")
