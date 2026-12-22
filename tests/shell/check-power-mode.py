#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Static checks for the power mode (ADR-0945).

Usage: check-power-mode.py [REPO_ROOT]

- The Control Center has a Power Mode control that reads and writes the
  daemon through PowerProfile, shows only what the daemon offers, and is part
  of the arranged controls in the shell and in Settings (same layout header).
- The class is one source in two packages (shell, Settings > Battery): the
  copies are identical.
- The daemon is asked on the system bus, both of its names are known, and the
  old route through powerdevil is gone.
- Plain words: the three names, the effects and the notes have Italian
  translations in the shell and in the Battery page; no word of the banned
  list is in them.
- The control uses the design tokens, a sliding choice (SegmentedControl), has
  an accessible name and no colour of its own.
- The taskbar icon, its tooltip, the popover buttons and the Island say
  "Power saver".
"""
import re
import sys
from pathlib import Path

root = Path(sys.argv[1]) if len(sys.argv) > 1 else Path(__file__).resolve().parents[2]
shell = root / "packages/distro-shell"
settings = root / "packages/distro-settings"
failures = []


def expect(ok, text):
    if not ok:
        failures.append(text)


def read(path):
    return path.read_text(encoding="utf-8")


header = read(shell / "src/powerprofile.h")
source = read(shell / "src/powerprofile.cpp")
control = read(shell / "src/qml/ControlPowerMode.qml")
center = read(shell / "src/qml/ControlCenter.qml")
grid = read(shell / "src/qml/ControlGrid.qml")
status = read(shell / "src/qml/TaskbarStatus.qml")
battery_cpp = read(shell / "src/systemstatus.cpp")
main_cpp = read(shell / "src/main.cpp")
po_shell = read(shell / "po/it/@DISTRO_ID@-shell.po")
po_battery = read(settings / "po/it/kcm_@DISTRO_ID@_battery.po")
po_personal = read(settings / "po/it/kcm_@DISTRO_ID@_personalisation.po")
battery_ui = read(settings / "battery/ui/main.qml")
banned = [w.strip().lower() for w in read(root / "tests/lint/banned-words.txt").splitlines() if w.strip() and not w.startswith("#")]

# 1. The class: both daemon names, the system bus, nothing of powerdevil.
expect("org.freedesktop.UPower.PowerProfiles" in source and "net.hadess.PowerProfiles" in source, "both daemon names are not known")
expect("systemBus()" in source, "the daemon is not asked on the system bus")
expect("PerformanceDegraded" in source and "PerformanceInhibited" in source, "the reason for Performance held back is not read")
expect("org.kde.Solid.PowerManagement" not in battery_cpp, "BatteryStatus still goes through powerdevil")
expect("PowerProfile" in main_cpp and '"PowerProfile"' in main_cpp, "PowerProfile is not registered for QML")
expect("BatteryStatus batteryStatus(&powerProfile)" in main_cpp, "BatteryStatus is not given the PowerProfile")

# 2. One source, two packages.
for name in ("powerprofile.h", "powerprofile.cpp"):
    other = settings / "battery" / name
    expect(other.exists() and read(other) == read(shell / "src" / name), f"{name} differs between the shell and Settings")
expect(read(shell / "src/controllayout.h") == read(settings / "personalisation/controllayout.h"), "controllayout.h differs between the shell and Settings")
expect('u"powermode"_s' in read(shell / "src/controllayout.h"), "the layout does not know the power mode control")
expect('"powermode"' in grid, "ControlGrid has no place for the power mode")
for needle in ('case "powermode": return PowerProfile.available', 'case "powermode": return powerModeControl', "ControlPowerMode {"):
    expect(needle in center, f"ControlCenter.qml lacks {needle!r}")
expect("ControlPowerMode.qml" in read(shell / "CMakeLists.txt"), "ControlPowerMode.qml is not built")
expect("powerprofile.cpp" in read(shell / "CMakeLists.txt") and "powerprofile.cpp" in read(settings / "battery/CMakeLists.txt"), "powerprofile.cpp is not built in both packages")
expect("PowerProfile" in read(settings / "battery/batterymodule.cpp") and "root.mode.setProfile" in battery_ui, "Settings > Battery does not offer the choice")

# 3. The control.
expect("SlidingHighlight" in control and "Accessible.RadioButton" in control and "Keys.onRightPressed" in control,
       "the control is not a segmented choice that the keyboard can move")
expect("PowerProfile.setProfile" in control and "PowerProfile.currentIndex" in control, "the control does not read and write the daemon")
expect("Accessible.Grouping" in control and "Accessible.name" in control, "the choice has no accessible name")
expect(not re.search(r'#[0-9a-fA-F]{3,8}\b|Qt\.rgba|duration:\s*\d', control), "the control has a colour or duration of its own")
expect("Tokens.color.warning" in control and "PowerProfile.performanceNote" in control, "the note on Performance is missing")
expect("BatteryStatus.present" in control, "no hint for Power saver without a battery")
expect("model: control.ids" in control and "syncIds" in control, "the choice is rebuilt at every answer of the daemon")

# 4. Words.
strings = []
for text in (source, control):
    strings += re.findall(r'i18n[a-z]*\((?:root\.domain,\s*)?"[^"]*",\s*"((?:[^"\\]|\\.)*)"', text)
expect(len(strings) >= 12, f"expected the new strings, found {len(strings)}")
for msgid in strings:
    if msgid in {"%1", "%1%"}:
        continue
    for word in banned:
        if re.search(rf"\b{re.escape(word)}\b", msgid, re.IGNORECASE):
            failures.append(f"banned word {word!r} in {msgid!r}")
    if msgid.startswith(("The power mode", "This computer", "Performance is", "Uses less", "A good mix", "The fastest", "Power mode", "Power Mode")):
        expect(f'msgid "{msgid}"' in po_shell or msgid in {"Power mode"}, f"no Italian translation in the shell for {msgid!r}")
for msgid in ("Power saver", "Balanced", "Performance", "Power Mode", "Power mode", "Uses less power. The computer is slower.",
              "A good mix of speed and power use.", "The fastest. Uses more power and may be louder.",
              "Performance is limited because the computer seems to be on your lap.", "Performance is limited because the computer is too hot.",
              "Performance is limited by the computer right now.", "The power mode could not be changed. Try again.",
              "This computer has no battery, so Power saver only makes it slower."):
    expect(f'msgid "{msgid}"' in po_shell, f"no Italian translation in the shell for {msgid!r}")
    if msgid != "Power Mode":
        expect(f'msgid "{msgid}"' in po_battery, f"no Italian translation in Battery for {msgid!r}")
expect('msgid "Power Mode"' in po_personal, "the Personalisation page has no Italian name for the control")
expect('msgid "Power saver on battery"' in po_battery, "the renamed switch has no Italian translation")
expect("Energy saver" not in battery_ui.replace("// ", ""), "Settings > Battery still says Energy saver in a string")

# 5. The same words everywhere.
expect("Power saver is on and the computer is slower. Click to switch to Balanced." in status, "the taskbar tooltip is not in the Power saver words")
expect("Power saver is on" in status and "Switch to Balanced power mode" in status, "the taskbar icon's accessible texts are not in the Power saver words")
for name in ("TaskbarWidgetPopover.qml", "TaskbarActivityPopover.qml"):
    text = read(shell / "src/qml" / name)
    expect("Turn Off Power Saver" in text and "Energy Saver" not in text, f"{name} still says Energy Saver")
expect('"Power saver"' in read(shell / "src/islandservice.cpp"), "the Island says something else than Power saver")
for text in (status,):
    expect("Power saving" not in text, "an old wording 'Power saving' is left in the taskbar")

# 6. The media card's cover (ADR-0948): rounded on the processor, with a stand-in.
media = read(shell / "src/qml/ControlMedia.qml")
expect("image://rounded/" in media and "Tokens.radius.tile" in media, "the cover does not go through the rounded provider with the tile radius")
expect("MultiEffect" not in media, "the cover is rounded by an effect that is not there without graphics acceleration")
expect("art.hasCover" in media and "audio-x-generic-symbolic" in media, "there is no stand-in for a missing cover")
expect('addImageProvider(u"rounded"_s' in main_cpp, "the rounded image provider is not registered")
expect("roundedimageprovider.cpp" in read(shell / "CMakeLists.txt") and "roundedimageprovidertest" in read(shell / "CMakeLists.txt"), "the rounded image provider or its test is not built")

if failures:
    for failure in failures:
        print(f"FAIL: {failure}")
    sys.exit(1)
print("power mode checks passed")
