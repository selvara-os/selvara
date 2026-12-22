#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Static checks for the desktop widgets and the Control Center's pages.

- A widget's card is told its size in cells under names the delegate's model
  roles do not hide, so the corner and Shift with an arrow key start from the
  size it has.
- The network, Bluetooth and Keep Awake details open inside the Control
  Center, and the top bar's menus use the same content.
- Nothing in a widget animates for ever.
"""
import re
import sys
from pathlib import Path

qml = Path(__file__).resolve().parents[2] / "packages/distro-shell/src/qml"
failures = []


def read(name):
    return (qml / f"{name}.qml").read_text(encoding="utf-8")


def expect(ok, text):
    if not ok:
        failures.append(text)


frame, layer = read("WidgetFrame"), read("WidgetLayer")
# The resize corner takes the press itself (tests/vm/test-widget-resize.py
# proves it with the pointer): a drag handler there lost the pointer to the
# card's own, and every widget moved instead of resizing.
corner = frame[frame.index("id: corner\n"):]
expect("MouseArea {" in corner and "preventStealing: true" in corner, "the resize corner must take the press with a MouseArea")
expect("DragHandler" not in corner, "a DragHandler on the resize corner loses to the card's move")
expect("!frame.resizing" in layer, "the card must follow the corner without an animation behind the pointer")
expect(not re.search(r"property int (columns|rows)\b", frame), "WidgetFrame declares columns or rows again")
expect("cellsWide: shownSize.columns" in layer and "cellsHigh: shownSize.rows" in layer, "the layer does not give a card its size")

center, page = read("ControlCenter"), read("ControlSubPage")
expect("networkRequested" not in center and "ControlSubPage {" in center, "details still leave the Control Center")
for name in ("NetworkContent", "BluetoothContent", "KeepAwakeChooser"):
    expect(f"{name} {{" in page, f"the page does not show {name}")
for panel, content in (("BluetoothPanel", "BluetoothContent"),):
    expect(f"{content} {{" in read(panel), f"{panel} does not use {content}")
expect("Keys.onEscapePressed: back()" in page and "Keys.onLeftPressed: back()" in page, "no way back by keyboard")

for path in list(qml.glob("*Widget*.qml")) + [qml / "KeepAwakeChooser.qml", qml / "ShellButton.qml"]:
    expect("Animation.Infinite" not in path.read_text(encoding="utf-8"), f"{path.name} animates for ever")

for failure in failures:
    print("FAIL:", failure)
if failures:
    sys.exit(1)
print("widget and Control Center page checks passed")
