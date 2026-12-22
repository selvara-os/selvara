#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Static checks for the batteries of devices (ADR-0937).

Usage: check-battery-devices.py [SHELL_PACKAGE]

- UPower is read by its own signals: no polling timer, no start of the
  service, only the system's own answers.
- The Batteries widget, the taskbar's device list and the Control Center all
  list what PowerDevices.combine gives, so a mouse on a receiver is shown
  like a Bluetooth one, each device once.
- The Control Center has a batteries page, reached from the battery control,
  which also shows on a computer with no battery of its own.
- Every new string has an Italian translation, and the new files are built.
"""
import re
import sys
from pathlib import Path

root = Path(__file__).resolve().parents[2]
shell = Path(sys.argv[1]) if len(sys.argv) > 1 else root / "packages/distro-shell"
src = shell / "src"
qml = src / "qml"
failures = []


def expect(ok, text):
    if not ok:
        failures.append(text)


def read(path):
    return path.read_text(encoding="utf-8")


cpp = read(src / "powerdevices.cpp")
header = read(src / "powerdevices.h")
levels = read(qml / "DeviceLevels.qml")
widget = read(qml / "BatteriesWidget.qml")
popover = read(qml / "TaskbarWidgetPopover.qml")
center = read(qml / "ControlCenter.qml")
sub = read(qml / "ControlSubPage.qml")
tile = read(qml / "ControlBattery.qml")
page = read(qml / "BatteriesContent.qml")
main = read(src / "main.cpp")
cmake = read(shell / "CMakeLists.txt")
po_it = read(shell / "po/it/@DISTRO_ID@-shell.po")
desktop = read(src / "desktopwidgets.cpp")

# 1. Nothing polls and nothing is started.
expect("QDBusServiceWatcher" in cpp and "isServiceRegistered" in cpp, "UPower is not read only when it is there")
expect("setInterval(60)" in cpp and cpp.count("QTimer") <= 1 and "setSingleShot(true)" in cpp, "PowerDevices has a timer besides the one that settles changes")
expect('"PropertiesChanged"' in cpp or "PropertiesChanged" in cpp, "the changes of a device are not followed")
expect("DeviceAdded" in cpp and "DeviceRemoved" in cpp, "devices that come and go are not followed")
for name, text in (("BatteriesContent", page), ("ControlBattery", tile), ("DeviceLevels", levels)):
    expect("Timer {" not in text, f"{name}.qml has a timer")

# 2. Everything that lists levels lists the same devices.
expect("PowerDevices.combine" in levels, "DeviceLevels does not combine UPower with Bluetooth")
expect("PowerDevices.combine" in widget and "PowerDevices" in widget and "onChanged" in widget, "the Batteries widget does not list UPower devices")
expect('u"Icon"_s' in read(shell / "src/bluetoothbattery.cpp") and "PowerDevices::combine" in read(shell / "src/powerdevices.cpp"),
       "bluetoothBatteries does not give the kind of device")
expect('qmlRegisterSingletonInstance("ShellPrivate", 1, 0, "PowerDevices"' in main, "PowerDevices is not registered")
expect("popover.face.levels.list" in popover, "the taskbar list does not read DeviceLevels")

# 3. The Control Center.
expect("openPage(\"batteries\")" in center, "the battery control does not open the page")
expect('cameFrom === "batteries" ? "battery"' in center, "closing the page does not return focus to the battery control")
expect("BatteryStatus.present || deviceLevels.list.length > 0" in center, "the battery control is hidden on a computer with no battery of its own")
expect('page.name === "batteries"' in sub and "BatteriesContent" in sub, "ControlSubPage does not host the batteries page")
expect("detailsRequested" in tile and "Accessible.name" in tile, "the battery control has no named way to the page")
expect(page.count("Accessible.name") >= 1 and "spoken" in page, "the batteries page rows have no names for screen readers")

# 4. Strings and build.
strings = [
    ("@info a device that reports no name", "Device"),
    ("@info a kind of device with a battery", "Mouse"),
    ("@info a kind of device with a battery", "Keyboard"),
    ("@info a kind of device with a battery", "Game Controller"),
    ("@info a kind of device with a battery", "Headset"),
    ("@info a kind of device with a battery", "Headphones"),
    ("@info a kind of device with a battery", "Phone"),
    ("@info a kind of device with a battery: keeps the computer on in a power cut", "Power Backup"),
    ("@title notification, %1 the name of a device", "%1 needs charging"),
    ("@info notification, %1 the name of a device, %2 its charge in percent", "%1 has %2% left. Charge it soon."),
    ("@action:button", "Show battery levels of devices"),
    ("@title:window the batteries of this computer and its devices", "Batteries"),
    ("@info:status a device's battery is almost empty", "Low, charge it soon"),
    ("@info:status no battery to show", "No battery found. A mouse, keyboard or headset appears here when it reports its level."),
    ("@info", "Mice, keyboards, controllers, headsets and phones appear here when they report a level"),
]
for ctx, text in strings:
    expect(f'msgctxt "{ctx}"\nmsgid "{text}"' in po_it, f"no Italian translation: {text!r}")
# Every i18n string of the new files that has a context is in the Italian file.
for path in (qml / "BatteriesContent.qml", qml / "ControlBattery.qml", src / "powerdevices.cpp"):
    for ctx, text in re.findall(r'i18nc\("([^"]+)",\s*"((?:[^"\\]|\\.)*)"', read(path)):
        expect(f'msgctxt "{ctx}"\nmsgid "{text}"' in po_it, f"{path.name}: no Italian translation: {text!r}")
expect("src/qml/BatteriesContent.qml" in cmake and "src/powerdevices.cpp" in cmake, "the new files are not in the build")
expect("powerdevicestest" in cmake, "powerdevicestest is not registered")

if failures:
    print("check-battery-devices: FAILED")
    for failure in failures:
        print(" -", failure)
    sys.exit(1)
print("check-battery-devices: ok")
