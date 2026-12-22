#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Static checks for the Control Center's app volume page (ADR-0935).

Usage: check-app-volume.py [SHELL_PACKAGE]

- The page is reached from the Sound control, is a section of the Sound page
  (ADR-0946, SoundContent) of ControlSubPage, and focus returns to the Sound
  control when it closes.
- The slider covers 0 to 200 with a mark at 100 and the warning colour above
  it; the hint is plain; slider writes are paced; a drag lifts a mute.
- Names for screen readers and the keyboard: each row's slider and buttons
  are named with the application.
- Nothing is read while the page is closed: AppMixer is connected to
  AppAudio only while active, and the page switches it on and off.
- Only design tokens: no colour or duration of its own beyond those
  PanelSlider also uses.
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


center = read(qml / "ControlCenter.qml")
sub = read(qml / "ControlSubPage.qml")
slider = read(qml / "MixerSlider.qml")
row = read(qml / "AppVolumeRow.qml")
content = read(qml / "AppVolumeContent.qml")
mixer = read(src / "appmixer.cpp")
audio = read(src / "appaudio.cpp")
match = read(src / "appaudiomatch.cpp")
cmake = read(shell / "CMakeLists.txt")
po_it = read(shell / "po/it/@DISTRO_ID@-shell.po")
control_slider = read(qml / "ControlSlider.qml")

# 1. The way in and out.
sound_page = read(qml / "SoundContent.qml")
expect('openPage("sound")' in center, "the Sound control does not open the Sound page")
# The page has the id of the control, so closing it focuses the control.
expect(": cameFrom);" in center and 'cameFrom === "apps"' not in center, "closing the Sound page does not return focus to the Sound control")
expect("SoundContent" in sub and 'page.name === "sound"' in sub, "ControlSubPage does not host the Sound page")
expect("AppVolumeContent {" in sound_page, "the Sound page does not hold the apps section")
expect("detailsRequested" in control_slider, "ControlSlider has no details button")

# 2. The slider: 0 to 200, a mark at 100, a warning colour above it.
expect(re.search(r"to:\s*200", slider) and re.search(r"from:\s*0", slider), "MixerSlider is not 0 to 200")
expect("normalX" in slider and "readonly property int normal: 100" in slider, "MixerSlider has no mark at 100")
expect("Tokens.color.warning" in slider, "MixerSlider does not draw the part above 100 in the warning colour")
expect("Keys.onPressed" in slider, "MixerSlider has no keyboard steps")
expect("maxVolumePercent = 200" in read(src / "appaudiomatch.h"), "the highest level is not 200")
expect("maxVolumePercent" in audio and "maxVolumePercent" in match, "AppAudio does not clamp to the highest level")
expect("Above 100 the sound can distort" in row, "the hint under a level above 100 is missing")
expect("setVolumePaced" in row and "PacedWrite" in read(src / "appaudio.h"), "slider writes are not paced")
expect("toggleMute" in row and "percent > 0" in row, "a drag does not lift a mute")

# 3. Names for screen readers.
expect("Accessible.name: i18nc" in row and row.count("Accessible.name") >= 4, "the rows lack names")
expect("QQC2.ToolButton" in row, "the row buttons are not the design ToolButton")
expect("Accessible.name: control.detailsLabel" in control_slider, "the Apps button lacks a name")

# 4. Nothing is read while the page is closed.
expect("connect(m_audio, &AppAudio::changed" in mixer and "disconnect(m_connection)" in mixer, "AppMixer is not connected only while active")
expect("m_wake.stop()" in mixer, "AppMixer keeps its timer while inactive")
expect("AppMixer.active = open" in content and "Component.onDestruction: AppMixer.active = false" in content, "the page does not switch AppMixer on and off")
for name, text in (("AppVolumeRow", row), ("AppVolumeContent", content), ("MixerSlider", slider)):
    expect("Timer {" not in text, f"{name}.qml has a timer of its own")
    expect(not re.search(r"duration:\s*\d", text), f"{name}.qml has a duration of its own")

# 5. Strings and build.
new = [
    ("@action:button opens the sound outputs, microphones and the volume of each app", "Devices and apps"),
    ("@title:window the volume of each application", "App Volume"),
    ("@info:status no application has sound", "No app is playing sound. When one does, it appears here."),
    ("@action:button turn the sound of one application back on", "Unmute %1"),
    ("@action:button silence one application", "Mute %1"),
    ("@action:button choose where one application plays its sound", "Where %1 plays sound"),
    ("@info plain hint under a volume above the normal level", "Above 100 the sound can distort"),
]
for ctx, text in new:
    expect(f'msgctxt "{ctx}"\nmsgid "{text}"' in po_it, f"no Italian translation: {text!r}")
for name in ("AppVolumeContent", "AppVolumeRow", "MixerSlider"):
    expect(f"src/qml/{name}.qml" in cmake, f"{name}.qml is not in the build")
for name in ("mixerrows.cpp", "appmixer.cpp"):
    expect(f"src/{name}" in cmake, f"{name} is not in the build")
expect("mixerrowstest" in cmake, "mixerrowstest is not registered")

if failures:
    print("check-app-volume: FAILED")
    for failure in failures:
        print(" -", failure)
    sys.exit(1)
print("check-app-volume: ok")
