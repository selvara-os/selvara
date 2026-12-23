#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Static checks for the control center and the screen recording notice.

Usage: check-control-center.py [SHELL_SRC]

- The screen recording notice reads as plain English, and every msgid it
  uses has an Italian translation in po/it.
- The Network tile without a Wi-Fi adapter does not offer "Show Wi-Fi
  networks"; it describes the network panel it opens.
- The slider's symbol stands before its line, out of the knob's reach
  (distro-design, PanelSlider).
- The controls are arranged inside the panel: "Edit Controls" does not open
  Settings, there is a way back to the defaults, nothing animates for ever,
  the shell and Settings share one layout model, and the editor's strings
  are translated.
"""
import re
import sys
from pathlib import Path

root = Path(__file__).resolve().parents[2]
shell = Path(sys.argv[1]) if len(sys.argv) > 1 else root / "packages/distro-shell"
src = shell / "src"
qml = src / "qml"
po_it = (shell / "po/it/@DISTRO_ID@-shell.po").read_text(encoding="utf-8")

failures = []


def expect(ok, text):
    if not ok:
        failures.append(text)


# 1. Screen recording notice.
recorder = (src / "screenrecorder.cpp").read_text(encoding="utf-8")
notice_ids = re.findall(r'i18nc\("@info notification, %1 is the file name", "([^"]+)"', recorder)
expect(len(notice_ids) == 2, f"expected 2 recording notice strings, found {len(notice_ids)}")
expect(not any("in Videos, in Screencasts" in s for s in notice_ids), "notice still reads 'in Videos, in Screencasts'")
for msgid in notice_ids:
    expect(f'msgid "{msgid}"' in po_it, f"no Italian translation for notice: {msgid!r}")

# 2. Network tile chevron label.
control_center = (qml / "ControlCenter.qml").read_text(encoding="utf-8")
expect("Show network details" in control_center, "ControlCenter.qml lacks the wired details label")
expect('msgid "Show network details"' in po_it, "no Italian translation for 'Show network details'")
expect(
    'NetworkStatus.wirelessAvailable ? i18nc("@action:button", "Show Wi-Fi networks")' in control_center,
    "Wi-Fi details label is not conditional on a Wi-Fi adapter",
)

# 3. The symbol is drawn over the knob in both sliders.
panel_slider = (qml.parents[2] / "distro-design" / "src" / "PanelSlider.qml").read_text(encoding="utf-8")
# The symbol stands before the line (ADR-0981): the knob never reaches it.
expect("leftPadding: iconName.length > 0 ? thickness" in panel_slider, "PanelSlider.qml: the line does not leave the symbol its room")
expect("x: control.leftPadding + control.visualPosition" in panel_slider, "PanelSlider.qml: the knob does not start after the symbol")

# 4. Arranging inside the panel.
expect("kcm_@DISTRO_ID@_personalisation" not in control_center, "Edit Controls still opens Settings")
expect("onClicked: controlCenter.editing = true" in control_center, "Edit Controls does not enter arranging")
expect("Settings.resetControls()" in control_center, "no way back to the default controls")
editor = control_center + "".join((qml / f"{name}.qml").read_text(encoding="utf-8")
                                  for name in ("ControlGrid", "ControlSlot", "ControlGallery"))
expect("Animation.Infinite" not in editor, "an animation of the editor never ends")
model = (src / "controllayout.h").read_bytes()
settings_model = shell.parent / "distro-settings/personalisation/controllayout.h"
expect(not settings_model.exists() or settings_model.read_bytes() == model,
       "controllayout.h differs between the shell and Settings")
for msgid in ("Restore Defaults", "Done", "Add Controls", "All controls are shown.", "Add %1", "Remove %1",
              "Make %1 wider", "Make %1 smaller", "Nothing is playing"):
    expect(f'msgid "{msgid}"' in po_it, f"no Italian translation for {msgid!r}")

if failures:
    for failure in failures:
        print(f"FAIL: {failure}")
    sys.exit(1)
print("control center checks passed")
