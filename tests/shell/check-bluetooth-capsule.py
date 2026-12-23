#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Static checks for Bluetooth in the taskbar's status capsule (ADR-0947).

Usage: check-bluetooth-capsule.py [SHELL_PACKAGE]

- Bluetooth is not a separate item before the capsule: it is inside the
  capsule's Grid, after the network symbol and before the sound symbol (so
  the order is network, Bluetooth, sound, battery, then the moons), and it
  has its own click, hover, keyboard and screen reader behaviour.
- It is the symbol's size in the Grid (even spacing) and takes its click
  from a margin around it; its click does not also open the Control Center.
- The symbols are ours (data/icons), one rune in three states, and the same
  rule is used by the Control Center, the notices of the Island and the
  Bluetooth panel: no WhiteSur "network-bluetooth-*" name is left in the
  shell.
- The tooltip strings have an Italian translation.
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


bar = read(qml / "TaskbarStatus.qml")

# 1. Inside the capsule, in order.
capsule_at = bar.index("id: capsule")
capsule_end = bar.index("The date and the time on one line")
capsule = bar[capsule_at:capsule_end]
before = bar[:capsule_at]
expect("BluezQt.Manager.connectedDevices" not in before, "a Bluetooth item still stands before the status capsule")
expect("network-bluetooth" not in bar, "TaskbarStatus.qml still names a WhiteSur Bluetooth symbol")
order = [capsule.find(marker) for marker in ("source: NetworkStatus.iconName", "id: bluetoothItem",
                                              "visible: AudioControl.available", "visible: BatteryStatus.present",
                                              "@DISTRO_ID@-do-not-disturb-symbolic")]
expect(all(at >= 0 for at in order), f"the capsule lacks one of its items: {order}")
expect(order == sorted(order), "the capsule's order is not network, Bluetooth, sound, battery, then the moons")

# 2. The item's behaviour.
item = capsule[capsule.index("id: bluetoothItem"):capsule.index("visible: AudioControl.available")]
expect("Accessible.role: Accessible.Button" in item and 'Accessible.name: i18nc("@action:button", "Bluetooth")' in item,
       "the Bluetooth item has no accessible button name")
expect("Accessible.description: stateText" in item, "the Bluetooth item does not say its state to a screen reader")
for key in ("Space", "Return", "Enter"):
    expect(f"Keys.on{key}Pressed: taskbarStatus.bluetoothRequested(bluetoothItem)" in item, f"Bluetooth: no {key} key")
expect("Accessible.onPressAction: taskbarStatus.bluetoothRequested(bluetoothItem)" in item, "Bluetooth: no press action")
expect("activeFocusOnTab: true" in item, "Bluetooth is not reached with Tab")
expect("gesturePolicy: TapHandler.ReleaseWithinBounds" in item, "Bluetooth: the click is not exclusive (the capsule would open too)")
expect(item.count("margin: Tokens.size.taskbarSpaceXs") == 2, "Bluetooth: hover and click do not reach past the symbol")
expect("width: Tokens.size.taskbarStatusIcon" in item, "Bluetooth: the item is not the symbol's size")
expect("BarHint {" in item and "edge: taskbarStatus.edge" in item, "Bluetooth: no tooltip, or it ignores the bar's edge")
expect("border.color: Tokens.color.focusRing" in item, "Bluetooth: no focus ring")
expect("BluezQt.Manager.usableAdapter !== null || BluezQt.Manager.bluetoothBlocked" in item,
       "Bluetooth shows on a computer with no Bluetooth")
expect("BluetoothIcon.name(bluetoothItem.on, bluetoothItem.connected)" in item, "Bluetooth: the symbol does not follow the shared rule")
expect("Tokens.motion.fast" in item, "Bluetooth: hover does not use the motion tokens")
expect("capsule.contentColor" in item, "Bluetooth: not drawn in the capsule's colour")

# 3. One rule and our symbols everywhere.
rule = read(qml / "BluetoothIcon.js")
for state, name in (("off", "bluetooth-off"), ("connected", "bluetooth-connected"), ("on", "bluetooth")):
    expect(f"@DISTRO_ID@-{name}-symbolic" in rule, f"BluetoothIcon.js lacks the {state} symbol")
expect(".pragma library" in rule, "BluetoothIcon.js is not a library")
expect("src/qml/BluetoothIcon.js" in read(shell / "CMakeLists.txt"), "BluetoothIcon.js is not built into the module")
paths = {}
for name in ("bluetooth", "bluetooth-connected", "bluetooth-off"):
    path = shell / f"data/icons/@DISTRO_ID@-{name}-symbolic.svg"
    expect(path.exists(), f"missing symbol {path.name}")
    if path.exists():
        paths[name] = read(path)
runes = {re.search(r'<path d="([^"]+)"', text).group(1) for text in paths.values()}
expect(len(runes) == 1, "the three Bluetooth symbols do not share one rune (it would jump between states)")
expect('stroke-opacity="0.3"' in paths.get("bluetooth-off", ""), "the off symbol is not faint")
expect("<circle" in paths.get("bluetooth-connected", ""), "the connected symbol has no dot")
for text in paths.values():
    expect('viewBox="0 0 24 24"' in text and 'stroke="#000000"' in text, "a Bluetooth symbol is not drawn like the other symbolic icons")

center = read(qml / "ControlCenter.qml")
expect('case "bluetooth": return BluetoothIcon.name(' in center, "the Control Center tile does not use the shared rule")
expect('import "BluetoothIcon.js" as BluetoothIcon' in center and 'import "BluetoothIcon.js" as BluetoothIcon' in bar,
       "a user of the rule does not import it")
for path in list(qml.glob("*.qml")) + list(qml.glob("*.js")) + list(src.glob("*.cpp")):
    # The names of audio devices (the sound page) choose the icon of a device by its kind; checked with that page.
    if path.name == "audiodevicenames.cpp":
        continue
    text = read(path)
    # The generic "bluetooth-symbolic" of the theme and WhiteSur's states are not used; a device's own icon is.
    found = re.findall(r'["\'](?:network-bluetooth-[a-z]+-symbolic|network-bluetooth-symbolic|bluetooth-symbolic)["\']', text)
    expect(not found, f"{path.name}: names a theme Bluetooth symbol {found}")

# 4. Strings.
po_it = read(shell / "po/it/@DISTRO_ID@-shell.po")
for msgid in ("Bluetooth is off", "Bluetooth is on", "Bluetooth: one device connected"):
    expect(f'msgid "{msgid}"' in po_it, f"no Italian translation for {msgid!r}")
expect('msgid_plural "Bluetooth: %1 devices connected"' in po_it, "no Italian plural for the connected tooltip")
for msgid in ("One device connected", "Off", "On", "Bluetooth"):
    expect(f'msgid "{msgid}"' in po_it, f"no Italian translation for {msgid!r}")

if failures:
    for failure in failures:
        print(f"FAIL: {failure}")
    sys.exit(1)
print("bluetooth capsule checks passed")
