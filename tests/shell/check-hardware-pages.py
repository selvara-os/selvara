#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Pages for hardware the computer does not have are hidden everywhere.

Settings (the sidebar) and the shell (Search) each carry the detection; the
two copies must be alike and both must use it.
"""
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2] / "packages"
for name in ("hardwarepresence.h", "hardwarepresence.cpp"):
    settings = (ROOT / "distro-settings/common" / name).read_text()
    shell = (ROOT / "distro-shell/src" / name).read_text()
    assert settings == shell, f"{name} differs between Settings and the shell"
backend = (ROOT / "distro-settings/app/settingsbackend.cpp").read_text()
assert "pageAvailable(" in backend, "the sidebar does not ask for the hardware"
runner = (ROOT / "distro-shell/src/settingsrunner.cpp").read_text()
assert "pageAvailable(" in runner, "Search does not ask for the hardware"
chooser = (ROOT / "distro-shell/src/qml/KeepAwakeChooser.qml").read_text()
assert "visible: BatteryStatus.present" in chooser, "the battery rule of Keep Awake shows without a battery"
print("hardware pages: ok")
