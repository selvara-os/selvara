#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""The taskbar's widgets and background applications (ADR-0918): the shared
list is the same in the shell and in Settings, every widget has a card, the
network ones keep their gates, and the new panels are built only when asked
for."""

from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parents[2]
SHELL = ROOT / "packages/distro-shell/src"
SETTINGS = ROOT / "packages/distro-settings/taskbar"


def read(path):
    return path.read_text(encoding="utf-8")


failures = []


def expect(condition, message):
    if not condition:
        failures.append(message)


header = read(SHELL / "taskbarwidgets.h")
expect(header == read(SETTINGS / "taskbarwidgets.h"), "taskbarwidgets.h differs between the shell and Settings")

ids = re.findall(r'u"(\w+)"_s', header.split("allIds()", 1)[1].split("}", 2)[0] + "}")
expect(len(ids) == 12, f"unexpected widget list: {ids}")
face = read(SHELL / "qml/TaskbarWidgetFace.qml")
popover = read(SHELL / "qml/TaskbarWidgetPopover.qml")
module = read(SETTINGS / "taskbarmodule.cpp")
for widget in ids:
    expect(f'case "{widget}":' in face, f"{widget}: no words for the bar")
    expect(f'case "{widget}": return {widget}Body;' in popover, f"{widget}: no card")
    expect(f'u"{widget}"_s' in module, f"{widget}: not named in Settings")

# Activities belong to the pill (owner, 5 December): no widget says what is
# going on.
for name in ("TaskbarWidgetFace.qml", "TaskbarWidgetRow.qml", "TaskbarWidgetPopover.qml"):
    found = re.search(r"\b(IslandTimer|Stopwatch|MediaPlayer|ScreenRecorder|Agents\.sessions|FocusSession)\b", read(SHELL / "qml" / name))
    expect(not found, f"{name}: a widget shows an activity of the pill ({found and found.group(0)})")

row = read(SHELL / "qml/TaskbarWidgetRow.qml")
# What a widget shows is read, and a limit asked for, only while it is on a
# bar that shows.
expect('readonly property bool onBar: widgets.watched && mode !== "overflow"' in row, "widgets are watched while hidden")
expect("Agents.setUsageViewer(capsule, on)" in row, "the usage widget does not say when it shows")
expect('id === "usage" ? Agents.usage.length > 0' in row, "the usage widget shows without an assistant")
expect('id === "weather" ? DesktopWidgets.weatherEnabled' in row, "the weather widget shows without the agreement")
expect("enableWeather" not in row + popover, "the taskbar must not turn the weather on")
expect('id === "battery" ? BatteryStatus.present' in row, "the battery widget shows without a battery")

for name in ("TaskbarWidgetRow.qml", "TaskbarTrayGrid.qml", "TaskbarStatus.qml"):
    text = read(SHELL / "qml" / name)
    expect(not re.search(r"\b(rows|columns): [^\n]*\b100\b", text), f"{name}: a Grid with 100 rows or columns")

# A Loader gives what it loads its own names ("item", "source", "status"):
# an id of the same name outside is hidden by them.
for name in ("TaskbarWidgetRow.qml", "TaskbarWidgetPopover.qml", "TrayButton.qml"):
    expect(not re.search(r"\bid: (item|source|status)\b", read(SHELL / "qml" / name)), f"{name}: an id a Loader would hide")

shell = read(SHELL / "qml/Shell.qml")
menu = read(SHELL / "qml/TaskbarMenu.qml")
dock = read(SHELL / "qml/Dock.qml")
for words in ("Add Widget", "Edit Widgets", "Taskbar Settings", "Settings", "Activity Monitor", "Show Desktop"):
    expect(f'"{words}")' in menu, f"the taskbar's menu lacks {words}")
expect("dock.emptyAt(bar" in dock and "Keys.onMenuPressed: dock.taskbarMenuRequested" in dock,
       "the taskbar's menu opens on an empty part of the bar and from the keyboard")
expect(re.search(r"DeferredSurface \{\s*factory: TaskbarMenu\b", shell), "TaskbarMenu is built at startup")
for panel in ("TaskbarWidgetPopover", "TaskbarTrayGrid"):
    expect(re.search(r"DeferredSurface \{\s*factory: " + panel + r"\b", shell), f"{panel} is built at startup")

if failures:
    print("\n".join(failures))
    sys.exit(1)
print("taskbar widgets: ok")
