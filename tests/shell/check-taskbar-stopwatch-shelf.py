#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Check the stopwatch and the files kept in the taskbar's activity pill.

Runs the real TaskbarActivity.qml under qml6, with stubs for the shell's
services and the design tokens. The stopwatch and the shelf are driven
through their stand-ins: the pill shows the running time, a paused stopwatch
with time on it stays listed, files kept show as a two-second event and then
as an activity until they are removed, and nothing shows while the taskbar
layout is off. Static checks cover the popover, the Island, the bar's drop
target and the Italian strings.
"""

import os
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
QML = ROOT / "packages/distro-shell/src/qml"
PO = ROOT / "packages/distro-shell/po/it/@DISTRO_ID@-shell.po"

SINGLETON_QMLDIR = """module ShellPrivate
singleton Settings 1.0 Settings.qml
singleton IslandService 1.0 IslandService.qml
singleton Tray 1.0 Tray.qml
singleton BatteryStatus 1.0 BatteryStatus.qml
singleton BluetoothBatteries 1.0 BluetoothBatteries.qml
singleton UpdatesStatus 1.0 UpdatesStatus.qml
singleton MediaPlayer 1.0 MediaPlayer.qml
singleton KeepAwake 1.0 KeepAwake.qml
singleton WebDownloads 1.0 WebDownloads.qml
singleton IslandTimer 1.0 IslandTimer.qml
singleton Stopwatch 1.0 Stopwatch.qml
singleton Agents 1.0 Agents.qml
singleton FileShelf 1.0 FileShelf.qml
singleton FocusSession 1.0 FocusSession.qml
singleton SessionControl 1.0 SessionControl.qml
singleton MediaQueue 1.0 MediaQueue.qml
ArtworkAccent 1.0 ArtworkAccent.qml
"""

SINGLETON = "pragma Singleton\nimport QtQuick\n"

STUBS = {
    "ShellPrivate/qmldir": SINGLETON_QMLDIR,
    "ShellPrivate/MediaQueue.qml": "pragma Singleton\nimport QtQml.Models\nListModel {\n    property bool available: false\n    property int currentIndex: -1\n}\n",
    "ShellPrivate/Settings.qml": SINGLETON + """QtObject {
    property bool taskbarLayout: true
    property string taskbarActivities: "taskbar"
    property bool islandEnabled: false
}
""",
    "ShellPrivate/IslandService.qml": SINGLETON + """QtObject {
    property bool microphoneInUse: false
    property bool microphoneByScreenRecording: false
    property bool microphoneMuted: false
    property bool cameraInUse: false
    property bool screenRecording: false
    property real recordingSince: 0
    property real screenRecordingSince: 0
    property int lowBatteryLevel: 20
    property string recordingApp: ""
    property string cameraApp: ""
    property string screenSharingText: ""
    property int recordingPid: 0
    signal osdProgress(string icon, int percent, int maximumPercent, string additionalText)
    signal osdText(string icon, string text)
    signal bluetoothDeviceConnected(string address)
    signal chargingStarted()
    function stopScreenRecording() {}
    function toggleMicrophoneMute() {}
}
""",
    "ShellPrivate/Tray.qml": SINGLETON + """QtObject {
    property bool screenSharing: false
    function screenSharingMenu(item) {}
}
""",
    "ShellPrivate/BatteryStatus.qml": SINGLETON + """QtObject {
    property bool present: false
    property bool charging: false
    property bool pluggedIn: false
    property int percent: 100
    property string timeText: ""
    property bool energySaverAvailable: false
    property bool energySaver: false
}
""",
    "ShellPrivate/BluetoothBatteries.qml": SINGLETON + """QtObject {
    property int revision: 0
    function coarse(address) { return false; }
    function shownPercent(address, percent) { return percent; }
}
""",
    "ShellPrivate/UpdatesStatus.qml": SINGLETON + """QtObject {
    property bool failed: false
    property bool visible: false
    property bool scheduled: false
    property string shortTitle: ""
    property string title: ""
    property string failureTitle: ""
    property string failureReason: ""
}
""",
    "ShellPrivate/MediaPlayer.qml": SINGLETON + """QtObject {
    property bool available: false
    property bool loaded: false
    property bool playing: false
    property bool canSeek: false
    property string title: ""
    property string artist: ""
    property string identity: ""
    property string artUrl: ""
    property string playerIcon: ""
    property real length: 0
    property real position: 0
    property var sources: []
    property string selectedSource: ""
    property string desktopEntry: ""
    function refreshPosition() {}
    function selectSource(service) {}
    function raise() { return true; }
}
""",
    "ShellPrivate/WebDownloads.qml": SINGLETON + """QtObject {
    property var downloads: []
}
""",
    "ShellPrivate/KeepAwake.qml": SINGLETON + """QtObject {
    property bool active: false
}
""",
    "ShellPrivate/IslandTimer.qml": SINGLETON + """QtObject {
    property bool running: false
    property bool paused: false
    property int remaining: 0
    property int total: 0
    property var presets: [1, 5, 10, 15, 30]
    function start(seconds) {}
    function stop() {}
}
""",
    "ShellPrivate/Agents.qml": SINGLETON + """QtObject {
    property var sessions: []
    property var lastFinished: ({})
    property var usage: []
    property bool usageShown: false
    signal finished()
    function setUsageShown(shown) { usageShown = shown; }
}
""",
    "ShellPrivate/Stopwatch.qml": SINGLETON + """QtObject {
    property bool running: false
    property bool hasTime: false
    property int seconds: 0
    property string text: "00:00"
    function clockText(value) { return "00:00"; }
    function start() {}
    function pause() {}
    function toggle() {}
    function reset() {}
}
""",
    "ShellPrivate/FileShelf.qml": SINGLETON + """QtObject {
    property int count: 0
    function add(url) { return true; }
    function remove(row) {}
    function clear() {}
}
""",
    "ShellPrivate/FocusSession.qml": SINGLETON + """QtObject {
    property QtObject source: null
}
""",
    "ShellPrivate/SessionControl.qml": SINGLETON + "QtObject {}\n",
    "ShellPrivate/ArtworkAccent.qml": """import QtQuick

QtObject {
    property bool found: false
    property color color: "transparent"
    property url source
}
""",
    "org/kde/kirigami/qmldir": "module org.kde.kirigami\nIcon 1.0 Icon.qml\nShadowedImage 1.0 ShadowedImage.qml\n",
    "org/kde/kirigami/Icon.qml": """import QtQuick

Item {
    property string source
    property string fallback
    property bool isMask: false
    property color color: "white"
}
""",
    "org/kde/kirigami/ShadowedImage.qml": """import QtQuick

Item {
    property int status: Image.Null
    property string source
    property bool asynchronous: false
    property size sourceSize: Qt.size(0, 0)
    property string fillMode
    property color color: "transparent"
    property real radius: 0
}
""",
    "org/kde/bluezqt/qmldir": "module org.kde.bluezqt\nsingleton Manager 1.0 Manager.qml\n",
    "org/kde/bluezqt/Manager.qml": SINGLETON + """QtObject {
    property var connectedDevices: []
    property bool bluetoothOperational: false
    property bool bluetoothBlocked: false
    property var usableAdapter: null
}
""",
    "org/kde/notificationmanager/qmldir": "module org.kde.notificationmanager\nNotifications 1.0 Notifications.qml\n",
    "org/kde/notificationmanager/Notifications.qml": """import QtQml.Models

ListModel {
    property bool showNotifications: false
    property bool showJobs: false
    property bool showExpired: false
    property bool showDismissed: false
    function suspendJob(index) {}
    function resumeJob(index) {}
    function killJob(index) {}
}
""",
    "org/selvara/design/qmldir": "module org.selvara.design\nsingleton Motion 1.0 Motion.qml\nsingleton Tokens 1.0 Tokens.qml\nsingleton ImageTokens 1.0 ImageTokens.qml\nsingleton Appearance 1.0 Appearance.qml\n",
    "org/selvara/design/Motion.qml": SINGLETON + """QtObject {
    readonly property bool reduced: true
    readonly property int fade: 0
    readonly property int cascade: 0
}
""",
    "org/selvara/design/Tokens.qml": SINGLETON + """QtObject {
    function textOn(background) { return "white"; }
    readonly property bool dark: true
    readonly property QtObject color: QtObject {
        readonly property color text: "white"
        readonly property color textSecondary: "grey"
        readonly property color control: "#333333"
        readonly property color controlHover: "#444444"
        readonly property color controlPressed: "#555555"
        readonly property color focusRing: "teal"
        readonly property color taskbarFocus: "green"
        readonly property color accent: "blue"
        readonly property color destructiveText: "red"
        readonly property color destructive: "red"
        readonly property color success: "green"
        readonly property color warning: "orange"
        readonly property color activityTimer: "gold"
        readonly property color activityTimerGround: "#553300"
        readonly property color tooltip: "black"
        readonly property color separator: "grey"
    }
    readonly property QtObject spacing: QtObject {
        readonly property int xxs: 2
        readonly property int xs: 4
        readonly property int s: 8
        readonly property int m: 12
        readonly property int l: 16
    }
    readonly property QtObject size: QtObject {
        readonly property int activityArt: 24
        readonly property int activityArtLarge: 96
        readonly property int activityGlyph: 16
        readonly property int activityRing: 16
        readonly property int taskbarStatusHeight: 32
        readonly property int taskbarButton: 36
        readonly property int iconSmall: 16
        readonly property int iconMedium: 22
        readonly property int icon: 16
    }
    readonly property QtObject font: QtObject {
        readonly property string family: "sans-serif"
        readonly property string data: "monospace"
        readonly property string textFamily: "sans-serif"
        readonly property int small: 11
        readonly property int caption: 12
        readonly property int label: 13
        readonly property int headline: 15
        readonly property int activityTime: 20
        readonly property int regular: 400
        readonly property int medium: 500
        readonly property int semibold: 600
        readonly property var tabular: ({ "tnum": 1 })
    }
    readonly property QtObject radius: QtObject {
        readonly property int xs: 4
        readonly property int s: 6
        readonly property int m: 8
        readonly property int activityArt: 8
        readonly property int activityArtLarge: 12
        readonly property int taskbarStatus: 8
    }
    readonly property QtObject motion: QtObject {
        readonly property bool enabled: false
        readonly property int normal: 0
        readonly property int fast: 0
        readonly property var easing: Easing.OutCubic
        readonly property var easingEmphasized: Easing.OutCubic
        readonly property int slow: 0
    }
}
""",
    "org/selvara/design/ImageTokens.qml": SINGLETON + """QtObject {
    readonly property color text: "white"
    readonly property color warning: "orange"
    readonly property color success: "green"
    readonly property color destructive: "red"
    readonly property color sharing: "purple"
    readonly property color island: "black"
}
""",
    "org/selvara/design/Appearance.qml": SINGLETON + """QtObject {
    readonly property int full: 2
    readonly property int animationLevel: 2
}
""",
    # The hover hint stands on a layer surface of its own (BarBubble), which
    # does not exist offscreen.
    "BarHint.qml": """import QtQuick
Item {
    property Item target
    property bool shown: false
    property string text
    property string edge: "bottom"
}
""",
    "BatteryGlyph.qml": """import QtQuick

Item {
    property int percent: 0
    property bool charging: false
    property bool pluggedIn: false
    property color color: "white"
}
""",
    "I18n.js": """function format(text, args) {
    let out = text;
    for (let i = 0; i < args.length; ++i)
        out = out.split("%" + (i + 1)).join(String(args[i]));
    return out;
}
function i18n(text) {
    return format(text, Array.prototype.slice.call(arguments, 1));
}
function i18nc(context, text) {
    return format(text, Array.prototype.slice.call(arguments, 2));
}
function i18ncp(context, singular, plural, count) {
    return format(count === 1 ? singular : plural, [count].concat(Array.prototype.slice.call(arguments, 4)));
}
""",
}

DRIVER = """import QtQuick

Item {
    id: host
    width: 480
    height: 60

    property int step: 0
    property int waitMs: 0

    function expect(condition, message) {
        if (!condition) {
            console.log("TASKBAR_FAIL " + message);
            Qt.exit(1);
        }
    }

    TaskbarActivity {
        id: pill
        anchors.verticalCenter: parent.verticalCenter
    }

    Timer {
        id: pace
        interval: 20
        repeat: true
        running: true
        onTriggered: {
            if (host.waitMs > 0) {
                host.waitMs -= interval;
                return;
            }
            host.run(host.step++);
        }
    }

    function run(index) {
        switch (index) {
        case 0:
            expect(pill.activities.length === 0 && !pill.shown, "an idle bar shows no activity");
            // A running stopwatch is listed and shows its time.
            Stopwatch.hasTime = true;
            Stopwatch.running = true;
            Stopwatch.seconds = 5;
            Stopwatch.text = "00:05";
            expect(pill.activities.indexOf("stopwatch") >= 0, "a running stopwatch is an activity");
            expect(pill.kind === "stopwatch", "the pill shows the stopwatch");
            expect(pill.activityText === "Stopwatch running, 00:05", "the stopwatch is spoken with its time: " + pill.activityText);
            break;
        case 1:
            // Paused with time on it: still listed, now paused.
            Stopwatch.running = false;
            expect(pill.activities.indexOf("stopwatch") >= 0, "a paused stopwatch with time stays listed");
            expect(pill.activityText === "Stopwatch paused, 00:05", "a paused stopwatch is spoken as paused");
            // Reset: nothing left to show.
            Stopwatch.hasTime = false;
            Stopwatch.seconds = 0;
            Stopwatch.text = "00:00";
            expect(pill.activities.length === 0 && !pill.shown, "a reset stopwatch is not an activity");
            break;
        case 2:
            // Files kept: the pill says so for two seconds, then stays on the shelf.
            FileShelf.count = 2;
            expect(pill.eventKind === "shelf", "files kept show as an event: used=" + pill.used + " before=" + pill.keptBefore + " event=" + pill.eventKind + " count=" + FileShelf.count);
            expect(pill.kind === "shelf", "the pill shows the files kept");
            expect(pill.activityText === "2 files kept", "the files kept are spoken with their number: " + pill.activityText);
            host.waitMs = 2200;
            break;
        case 3:
            expect(pill.eventKind === "", "the files kept event ends");
            expect(pill.activities.indexOf("shelf") >= 0 && pill.kind === "shelf", "the files kept stay listed");
            // Removing them: nothing left, and no event for a removal.
            FileShelf.count = 0;
            expect(pill.activities.length === 0 && !pill.shown, "no files kept, no activity");
            expect(pill.eventKind === "", "a removal shows no event");
            break;
        case 4:
            console.log("TASKBAR_CHECKS_OK");
            Qt.exit(0);
            break;
        }
    }
}
"""


def write_stubs(root):
    for name, text in STUBS.items():
        path = root / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text, encoding="utf-8")


def pill_source():
    return rewritten("TaskbarActivity.qml")


# The parts of the pill, copied beside it.
PARTS = ["ActivityArtwork", "ActivityFace", "ActivityGlyph", "ActivityLine", "ActivityRing", "ActivityWaves",
         "MorphIcon", "PillButton", "RollingText", "TaskbarActivityColumn"]


def rewritten(name):
    text = (QML / name).read_text(encoding="utf-8")
    # The build replaces the identifier; the test uses a fixed name.
    text = text.replace("@DISTRO_ID@", "selvara")
    # The shell's own module is not there: its parts are copied beside.
    text = text.replace("import ShellQml\n", "")
    # Springs are the design module's C++ type: values jump here.
    text = re.sub(r"\n *Spring on \w+ \{[^{}]*\}", "", text)
    # QML property names cannot start with a capital: the stub's level is "full".
    text = text.replace("Appearance.Full", "Appearance.full")
    text = re.sub(r"\b(i18ncp|i18nc|i18n)\(", r"I18n.\1(", text)
    text = text.replace("import QtQuick\n", 'import QtQuick\nimport "I18n.js" as I18n\n', 1)
    return text


def static_checks():
    failures = []
    pill = (QML / "TaskbarActivity.qml").read_text(encoding="utf-8")
    popover = (QML / "TaskbarActivityPopover.qml").read_text(encoding="utf-8")
    dock = (QML / "Dock.qml").read_text(encoding="utf-8")
    po = PO.read_text(encoding="utf-8")

    def check(condition, message):
        if not condition:
            failures.append(message)

    # Timers: the pill keeps its three (turns, event, clock), the popover its
    # two (the place in the track, the age of the usage limits).
    check(len(re.findall(r"^\s*Timer \{", pill, re.M)) == 3, "the pill's timers changed")
    check(len(re.findall(r"^\s*Timer \{", popover, re.M)) == 2 and len(re.findall(r"id: agents\b[\s\S]{0,400}?Timer \{", popover)) == 1, "the popover's timers changed")
    check("Stopwatch.hasTime" in pill and "FileShelf.count > 0" in pill, "the pill does not list the stopwatch and the shelf")
    check('keys: ["text/uri-list"]' in dock, "the bar has no shelf drop target")
    check(dock.index("id: shelfDrop") < dock.index("application/x-@DISTRO_ID@-desktop-id"),
          "the shelf drop target comes after the application drop area")
    check("quickBody" not in popover and "Quick start" not in popover, "the popover still has the quick start (removed by the owner)")

    # Every new string has an Italian translation.
    entries = set()
    for block in re.split(r"\n\n+", po):
        context = re.search(r'^msgctxt "(.*)"$', block, re.M)
        msgid = re.search(r'^msgid "(.*)"$', block, re.M)
        if context and msgid:
            entries.add((context.group(1), msgid.group(1)))
    new_strings = [
        ("@title the stopwatch of the taskbar", "Stopwatch"),
        ("@title the stopwatch of the taskbar, paused", "Stopwatch · Paused"),
        ("@title the number of files kept for the session", "%1 file kept"),
        ("@title the files kept for the session", "Kept files"),
        ("@info:status the stopwatch", "Running"),
        ("@info:status the stopwatch", "Paused"),
        ("@info:status", "Drag them out"),
        ("@info", "These are copies in Temporary. Drag one out to use it. Removing one deletes only the copy."),
        ("@info:whatsthis", "Opens the file"),
        ("@info:accessibility %1 time counted", "Stopwatch running, %1"),
        ("@info:accessibility %1 time counted", "Stopwatch paused, %1"),
        ("@info:accessibility %1 time counted", "Stopwatch, %1"),
        ("@info:accessibility %1 number of files kept", "%1 file kept"),
        ("@action:button the stopwatch", "Start"),
        ("@action:button the stopwatch", "Pause"),
        ("@action:button the stopwatch", "Resume"),
        ("@action:button put the stopwatch back to zero", "Reset"),
        ("@action:button take a file out of the kept list", "Remove %1"),
        ("@action:button take all files out of the kept list", "Clear All"),
    ]
    for context, msgid in new_strings:
        check((context, msgid) in entries, f"no Italian string for [{context}] {msgid}")
    return failures


def main():
    qml = shutil.which("qml6") or "/usr/lib/qt6/bin/qml"
    failures = static_checks()
    if failures:
        for message in failures:
            print("FAIL:", message)
        return 1
    with tempfile.TemporaryDirectory() as path:
        root = Path(path)
        runtime = root / "runtime"
        runtime.mkdir(mode=0o700)
        write_stubs(root)
        (root / "TaskbarActivity.qml").write_text(pill_source(), encoding="utf-8")
        for part in PARTS:
            (root / f"{part}.qml").write_text(rewritten(f"{part}.qml"), encoding="utf-8")
        (root / "Test.qml").write_text(DRIVER, encoding="utf-8")
        env = dict(os.environ, QT_QPA_PLATFORM="offscreen", QT_QUICK_BACKEND="software",
                   XDG_RUNTIME_DIR=str(runtime), DBUS_SESSION_BUS_ADDRESS=f"unix:path={root}/no-bus",
                   QML_IMPORT_PATH=str(root))
        result = subprocess.run([qml, str(root / "Test.qml")], env=env, timeout=60,
                                capture_output=True, text=True, check=False)
    output = result.stdout + result.stderr
    if "TASKBAR_CHECKS_OK" not in output or result.returncode != 0:
        failed = re.findall(r"TASKBAR_FAIL (.*)", output)
        print("taskbar stopwatch and shelf checks failed:", failed[0] if failed else output[-3000:])
        return 1
    if "Binding loop" in output:
        print("binding loop reported:", output[output.index("Binding loop"):][:400])
        return 1
    print("taskbar stopwatch and shelf checks passed: stopwatch in the pill, files kept event and listing, "
          "removal, layout off, static wiring, Italian strings")
    return 0


if __name__ == "__main__":
    sys.exit(main())
