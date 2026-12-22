#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Static checks for the Control Center's Sound page (ADR-0946).

Usage: check-sound-page.py [SHELL_PACKAGE]

- The Sound control opens the Sound page (the old "apps" page is gone), the
  page is hosted by ControlSubPage, and holds the outputs, the inputs and
  the apps section (AppVolumeContent, ADR-0935).
- AudioControl lists outputs and inputs with friendly names and symbols, a
  note for a muted or quiet device, never lists the monitor of an output as
  a microphone, and reuses setOutput for the outputs.
- The rows are the Bluetooth page's device row (MenuItemRow), follow the
  devices by id (no rebuild while a level moves), are radio buttons for
  screen readers, and the arrow keys move between them.
- Only design tokens: no colour, duration or timer of the page's own.
- Every string of the page has an Italian translation; the new files are in
  the build; the naming rule has its test.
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
page = read(qml / "SoundContent.qml")
rows = read(qml / "AudioDeviceList.qml")
panel = read(qml / "SoundPanel.qml")
controls_h = read(src / "controls.h")
controls = read(src / "controls.cpp")
names_h = read(src / "audiodevicenames.h")
names = read(src / "audiodevicenames.cpp")
cmake = read(shell / "CMakeLists.txt")
po_it = read(shell / "po/it/@DISTRO_ID@-shell.po")

# 1. The way in and out.
expect('openPage("sound")' in center and 'openPage("apps")' not in center, "the Sound control does not open the Sound page")
expect('page.name === "sound" ? sound' in sub and "SoundContent {" in sub, "ControlSubPage does not host the Sound page")
expect('"apps"' not in sub, "ControlSubPage still has the old apps page")
expect("Devices and apps" in center, "the Sound control's button does not say what the page has")
for section in ('"Output"', '"Input"', '"Apps"'):
    expect(section in page, f"the Sound page has no {section} section")
expect("AppVolumeContent {" in page and "open: content.open" in page, "the apps section is not hosted with the page's open state")
expect("settingsText" in page and "kcm_pulseaudio" in page, "the Sound page has no way to Sound Settings")

# 2. What the page lists.
expect("id: outputs" in page and "AudioControl.outputs" in page and "AudioControl.setOutput(id)" in page, "outputs are not listed and chosen")
expect("id: inputs" in page and "AudioControl.inputs" in page and "AudioControl.setInput(id)" in page, "inputs are not listed and chosen")
expect("showLevel: true" in page, "microphones do not show their level")
expect("AudioControl.inputVolume" in page and "AudioControl.inputMuted" in page, "the microphone in use has no level and mute")
expect("outputProblem" in page and "AudioControl.muted" in page and "AudioControl.volume <= 15" in page, "no hint for an output that is muted or quiet")
expect('objectName: "outputFix"' in page and "AudioControl.muted = false" in page and "AudioControl.volume = 50" in page, "the hint has no way to mend it on the page")
expect("AudioDeviceList {" in panel and "MenuItemRow" not in panel, "the top bar's Sound menu does not use the shared list")

# 3. AudioControl and the names.
for prop in ("outputs", "inputs", "inputAvailable", "inputVolume", "inputMuted"):
    expect(re.search(rf"Q_PROPERTY\([^)]*\b{prop}\b", controls_h) is not None, f"AudioControl lacks {prop}")
expect("Q_INVOKABLE void setInput(int id)" in controls_h and "Q_INVOKABLE void setOutput(int id)" in controls_h, "setInput or setOutput missing")
expect("isMonitor" in controls and ".monitor" in controls and "!isMonitor(source)" in controls, "monitors of outputs can be listed as microphones")
expect("AudioDeviceNames::describe" in controls and "AudioDeviceNames::uniqueNames" in controls and "AudioDeviceNames::levelNote" in controls,
       "AudioControl does not use the naming rule")
for key in ('u"icon"_s', 'u"kind"_s', 'u"muted"_s', 'u"volume"_s', 'u"note"_s', 'u"current"_s'):
    expect(key in controls, f"a device map lacks {key}")
expect("Qt::UniqueConnection" in controls and "scheduleOutputs" in controls and "scheduleInputs" in controls, "device changes are not coalesced")
expect("PacedWrite m_inputPaced" in controls_h, "microphone level writes are not paced")
expect("percent > 0 && m_source->isMuted()" in controls, "a drag of the microphone level does not lift a mute")
expect("PulseAudioQt" not in names_h and "PulseAudioQt" not in names, "the naming rule depends on the sound server (it must be testable without one)")
for word in ("HDMI / monitor", "USB audio", "Speakers", "Headphones", "Headset", "Microphone", "Bluetooth audio"):
    expect(f'"{word}"' in names, f"the naming rule has no {word!r}")
expect("jargonWords" in names and "analog" in names and "stereo" in names, "the naming rule does not strip the server's words")
expect("audiodevicenamestest" in cmake and "autotests/audiodevicenamestest.cpp" in cmake, "audiodevicenamestest is not registered")
expect((shell / "autotests/audiodevicenamestest.cpp").exists(), "audiodevicenamestest.cpp is missing")

# 4. The rows.
expect("MenuItemRow" in rows, "the rows are not the device row of the Bluetooth page")
expect("ListModel" in rows and "rows.set(index" in rows and "rows.move(" in rows and "rows.remove(" in rows, "the rows do not follow the devices by id")
expect("deviceId" in rows and "required property int id" not in rows, "a row property is called id")
expect("Accessible.role: Accessible.RadioButton" in rows and "Accessible.checked" in rows and "Accessible.name: row.name" in rows, "rows are not radio buttons with a name")
expect("Keys.onDownPressed" in rows and "Keys.onUpPressed" in rows, "the arrow keys do not move between rows")
expect("active: row.current" in rows, "the device in use is not marked")
expect("Accessible.role: Accessible.Grouping" in rows and "accessibleName" in rows, "the list has no name for screen readers")

# 5. Only tokens.
for name, text in (("AudioDeviceList", rows), ("SoundContent", page)):
    expect(not re.search(r"duration:\s*\d", text), f"{name}.qml has a duration of its own")
    expect(not re.search(r"#[0-9a-fA-F]{3,8}\b", text), f"{name}.qml has a colour of its own")
    expect(not re.search(r"pixelSize:\s*\d", text), f"{name}.qml has a font size of its own")
    expect("Timer {" not in text, f"{name}.qml has a timer of its own")
    expect("Animation.Infinite" not in text, f"{name}.qml animates for ever")
# What moves honours Reduce motion.
expect("!Motion.reduced" in page and page.count("Tokens.motion.enabled") >= 2, "the hint under the outputs does not honour reduced motion")

# 6. Strings and build.
for path in (qml / "SoundContent.qml", qml / "AudioDeviceList.qml", src / "audiodevicenames.cpp"):
    text = read(path)
    for ctx, msg in re.findall(r'i18nc\(\s*"([^"]+)",\s*"([^"]+)"', text):
        expect(f'msgctxt "{ctx}"\nmsgid "{msg}"' in po_it, f"no Italian translation in {path.name}: {msg!r}")
expect('msgctxt "@action:button opens the sound outputs, microphones and the volume of each app"\nmsgid "Devices and apps"' in po_it,
       "no Italian translation: Devices and apps")
for name in ("AudioDeviceList", "SoundContent"):
    expect(f"src/qml/{name}.qml" in cmake, f"{name}.qml is not in the build")
expect("src/audiodevicenames.cpp" in cmake, "audiodevicenames.cpp is not in the build")

# 7. The pictures: the devices of the scenario and the matrix.
here = Path(__file__).resolve().parent
devices = read(here / "sound-page-devices.sh")
captures = read(here / "sound-page-captures.sh")
shots = read(here / "app-volume-shots.sh")
driver = read(here / "app-volume-driver.py")
expect("set-sink-mute ${hdmi} 1" in devices and "${hdmi} 6%" in devices, "the fixture has no monitor output stored muted at 6 percent")
expect("with_sink" in devices and "device.bus=usb" in devices and "bluez_output" in devices and "Audio/Source" in devices,
       "the fixture lacks the USB, Bluetooth or microphone devices")
expect("AUDIO_SETUP" in shots and 'bash ${AUDIO_SETUP}' in shots, "app-volume-shots.sh has no AUDIO_SETUP hook")
expect('"pactl"' in driver and '"wheel"' in driver, "the driver lacks the pactl or wheel steps")
for combination in ("dark", "light", "en", "it"):
    expect(combination in captures, f"the captures do not cover {combination}")
expect("sound-page-devices.sh" in captures and "out/screens/sound-page" in captures, "the captures do not use the fixture or the folder")

if failures:
    print("check-sound-page: FAILED")
    for failure in failures:
        print(" -", failure)
    sys.exit(1)
print("check-sound-page: ok")
