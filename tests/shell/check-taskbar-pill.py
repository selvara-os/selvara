#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Drive the real taskbar activity pill and its popover offscreen.

Uses the installed design module (with the tree's Tokens.qml and Motion.qml),
the real Kirigami and stubs for the shell's services. Checks the bubble of a
second activity, the swap, rotation only from three activities, the order of
the popover's cards, and that Qt reports no QML error or binding loop, with
full and with reduced motion. With --render DIR it also saves pictures of the
states there. Skipped when the design module is not installed.
"""

import importlib.util
import os
import re
import shutil
import struct
import subprocess
import sys
import tempfile
import zlib
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
QML = ROOT / "packages/distro-shell/src/qml"
DESIGN = ROOT / "packages/distro-design/src"
INSTALLED = Path("/usr/lib/x86_64-linux-gnu/qt6/qml/org/selvara/design")

spec = importlib.util.spec_from_file_location("shelf", Path(__file__).with_name("check-taskbar-stopwatch-shelf.py"))
shelf = importlib.util.module_from_spec(spec)
spec.loader.exec_module(shelf)

S = shelf.SINGLETON


def rewritten(text):
    for key in ("@DISTRO_COLOR_BRAND@", "@DISTRO_COLOR_ACCENT@"):
        text = text.replace(key, "#2FAE85")
    text = text.replace("import ShellQml\n", "")
    text = text.replace("@DISTRO_ID@", "selvara").replace("@DISTRO_NAME@", "SelvaraOS").replace("@DISTRO_MAINTAINER@", "x")
    text = re.sub(r"\b(i18ncp|i18nc|i18n)\(", r"I18n.\1(", text)
    return text.replace("import QtQuick\n", 'import QtQuick\nimport "I18n.js" as I18n\n', 1)


def stubs():
    out = {name: text for name, text in shelf.STUBS.items()
           if name.startswith(("ShellPrivate/", "org/kde/bluezqt", "I18n", "BatteryGlyph"))}
    del out["BatteryGlyph.qml"]
    out["ShellPrivate/qmldir"] += "singleton Feed 1.0 Feed.qml\n"

    def change(name, old, new):
        assert old in out[name], (name, old)
        out[name] = out[name].replace(old, new)

    change("ShellPrivate/IslandTimer.qml", "function stop() {}",
           "function stop() {}\n    function pause() {}\n    function resume() {}\n    function addTime(s) {}")
    change("ShellPrivate/UpdatesStatus.qml", 'property bool failed: false', 'property bool failed: false\n    function dismiss() {}')
    change("ShellPrivate/MediaPlayer.qml", "function refreshPosition() {}",
           "function refreshPosition() {}\n    function playPause() {}\n    function next() {}\n    function previous() {}\n    function setPosition(s) {}")
    out["ShellPrivate/FileShelf.qml"] = S + """ListModel {
    function add(url) { append({ url: url, name: url.split("/").pop() }); return true; }
    function clear2() {}
}
"""
    out["ShellPrivate/SessionControl.qml"] = S + """QtObject {
    function iconForUrl(url) { return url.endsWith("pdf") ? "application-pdf" : "image-png"; }
    function openUrl(url) {}
    function showFile(url) {}
    function openSettings(page) {}
}
"""
    out["ShellPrivate/Feed.qml"] = S + "QtObject {\n    property var model: null\n}\n"
    out["org/kde/notificationmanager/qmldir"] = shelf.STUBS["org/kde/notificationmanager/qmldir"]
    out["org/kde/notificationmanager/Notifications.qml"] = """import QtQml
import QtQml.Models
import ShellPrivate

ListModel {
    enum State { JobStateRunning, JobStateSuspended, JobStateStopped }
    dynamicRoles: true
    property bool showNotifications: false
    property bool showJobs: false
    property bool showExpired: false
    property bool showDismissed: false
    function suspendJob(index) {}
    function resumeJob(index) {}
    function killJob(index) {}
    Component.onCompleted: Feed.model = this
}
"""
    out["org/kde/taskmanager/qmldir"] = "module org.kde.taskmanager\nAbstractTasksModel 1.0 AbstractTasksModel.qml\n"
    out["org/kde/taskmanager/AbstractTasksModel.qml"] = "import QtQml\nQtObject {\n    enum Role { AppPid = 1 }\n}\n"
    out["BatteryGlyph.qml"] = shelf.STUBS["BatteryGlyph.qml"]
    out["BarHint.qml"] = shelf.STUBS["BarHint.qml"]
    # The popup without its layer surface: the panel alone.
    out["ShellPopup.qml"] = """import QtQuick
import org.selvara.design

Item {
    id: popup
    property string title
    property var motionPreset
    property real panelRadius
    property real panelWidth
    property real panelHeight
    property real panelX
    property real panelY
    property real triggerX
    property bool besideBar
    property bool leavesWithBar: false
    readonly property real besideHeight: 1000
    function besideX(width) { return 0; }
    function besideY(height) { return 0; }
    property rect reservedArea
    property bool opened: false
    property real screenWidth: 1920
    property real screenHeight: 1080
    readonly property real maxPanelHeight: 1000
    readonly property Item activeFocusItem: null
    default property alias content: panel.data
    function moveTo(item) {}
    function setTrigger(item) {}
    function toggle() { opened = !opened; }
    function close() { opened = false; }
    width: panelWidth
    height: panelHeight
    visible: opened
    Rectangle {
        id: panel
        anchors.fill: parent
        radius: popup.panelRadius
        color: Tokens.dark ? "#1C1F1E" : "#F4F5F4"
        border.color: Tokens.color.border
    }
}
"""
    return out


def png(path, size, a, b):
    rows = b""
    for y in range(size):
        rows += b"\0"
        for x in range(size):
            t = (x + y) / (2 * size)
            ring = ((x - size * 0.65) ** 2 + (y - size * 0.4) ** 2) ** 0.5 < size * 0.22
            rows += bytes(255 if ring else int(a[i] * (1 - t) + b[i] * t) for i in range(3))

    def chunk(tag, data):
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data))

    path.write_bytes(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", size, size, 8, 2, 0, 0, 0))
                     + chunk(b"IDAT", zlib.compress(rows)) + chunk(b"IEND", b""))


DRIVER = r"""import QtQuick
import QtQuick.Window
import ShellPrivate
import org.selvara.design

Window {
    id: host
    width: 760
    height: 900
    visible: true
    color: "#0E1311"

    readonly property string out: "@OUT@"
    readonly property string art1: "@ART1@"
    readonly property string art2: "@ART2@"
    property var steps: []
    property int at: 0
    property string firstTurn

    function expect(condition, message) {
        if (!condition) {
            console.log("PILL_FAIL " + message);
            Qt.exit(1);
        }
    }

    Rectangle {
        id: bar
        x: 20
        y: 20
        width: 460
        height: 72
        radius: 20
        color: "#171B19"
        TaskbarActivity {
            id: pill
            anchors.right: parent.right
            anchors.rightMargin: 24
            anchors.verticalCenter: parent.verticalCenter
            onOpenRequested: popover.openFor(this)
        }
    }
    TaskbarActivityPopover {
        id: popover
        x: 20
        y: 100
    }

    QtObject {
        id: focusStub
        property int phase: 0
        property bool running: true
        property real remaining: 1122
        property real length: 1500
        function phaseText() { return "Focus, session 2 of 4"; }
        function timeText(s) { return "18:42"; }
        function toggle() {}
        function setFocusEnded() {}
    }

    function reset() {
        popover.close();
        MediaPlayer.available = false;
        MediaPlayer.playing = false;
        IslandTimer.running = false;
        Stopwatch.hasTime = false;
        Stopwatch.running = false;
        FileShelf.clear();
        FocusSession.source = null;
        IslandService.microphoneInUse = false;
        IslandService.microphoneByScreenRecording = false;
        IslandService.screenRecording = false;
        IslandService.cameraInUse = false;
        IslandService.recordingApp = "";
        BatteryStatus.present = false;
        BatteryStatus.charging = false;
        KeepAwake.active = false;
        UpdatesStatus.visible = false;
        if (Feed.model)
            Feed.model.clear();
        pill.eventKind = "";
    }
    function music() {
        MediaPlayer.title = "Under the Canopy";
        MediaPlayer.artist = "Moss & Fern";
        MediaPlayer.identity = "Elisa";
        MediaPlayer.artUrl = art1;
        MediaPlayer.length = 214;
        MediaPlayer.position = 81;
        MediaPlayer.canSeek = true;
        MediaPlayer.loaded = true;
        MediaPlayer.playing = true;
        MediaPlayer.available = true;
    }
    function timer() {
        IslandTimer.total = 600;
        IslandTimer.remaining = 372;
        IslandTimer.running = true;
    }
    function download(percent) {
        Feed.model.append({ jobDetails: { state: 0, percentage: percent, destUrl: "file:///home/u/Downloads/debian-13.iso", effectiveDestUrl: "",
            descriptionValue1: "https://example.org/debian-13.iso", totalFiles: 1, summary: "", applicationName: "Browser",
            suspendable: true, killable: true, totalBytes: 734003200, processedBytes: 307232768, speed: 11534336 } });
    }

    function shot(item, name) {
        if (out.length === 0) {
            next();
            return;
        }
        item.grabToImage(result => {
            result.saveToFile(out + "/" + name + ".png");
            next();
        });
    }
    function next() {
        if (at >= steps.length) {
            console.log("PILL_CHECKS_OK");
            Qt.exit(0);
            return;
        }
        const step = steps[at++];
        console.log("STEP " + at + " " + (step[1] ? step[1][1] : ""));
        step[0]();
        wait.interval = step[2] || 900;
        wait.item = step[1];
        wait.restart();
    }
    Timer {
        id: wait
        property var item
        onTriggered: {
            if (!item)
                host.next();
            else
                host.shot(item[0] === "bar" ? bar : popover, item[1]);
        }
    }

    function state(name, make) {
        return [() => { reset(); make(); }, ["bar", "pill-" + name]];
    }

    Component.onCompleted: {
        steps = [
            state("music", () => music()),
            [() => pill.testHover = true, ["bar", "pill-music-controls"], 900],
            [() => pill.testHover = false, null, 100],
            state("timer", () => timer()),
            state("stopwatch", () => { Stopwatch.hasTime = true; Stopwatch.running = true; Stopwatch.seconds = 754; Stopwatch.text = "12:34"; }),
            state("focus", () => FocusSession.source = focusStub),
            state("download", () => download(42)),
            state("call", () => { IslandService.recordingApp = "Jitsi Meet"; IslandService.recordingSince = Date.now() - 245000; IslandService.microphoneInUse = true; IslandService.cameraInUse = true; }),
            state("recording", () => { IslandService.screenRecordingSince = Date.now() - 67000; IslandService.screenRecording = true; }),
            state("lowbattery", () => { BatteryStatus.present = true; BatteryStatus.percent = 12; BatteryStatus.timeText = "24 min left"; }),
            state("charging", () => { BatteryStatus.present = true; BatteryStatus.percent = 56; BatteryStatus.charging = true; IslandService.chargingStarted(); }),
            state("bluetooth", () => { BluezQtStub.devices(); IslandService.bluetoothDeviceConnected("AA"); }),
            state("volume", () => IslandService.osdProgress("audio-volume-high-symbolic", 64, 100, "")),
            state("updates", () => { UpdatesStatus.visible = true; UpdatesStatus.shortTitle = "Update ready"; UpdatesStatus.title = "An update is ready"; }),
            state("shelf", () => { FileShelf.add("file:///home/u/Pictures/forest.png"); FileShelf.add("file:///home/u/Documents/notes.pdf"); pill.eventKind = ""; }),
            state("privacy", () => { IslandService.cameraInUse = true; IslandService.cameraApp = "Camera"; }),

            [() => { reset(); music(); }, null],
            [() => timer(), ["bar", "pill-two"]],
            [() => {
                expect(pill.activities.length === 2 && pill.secondKey.length > 0 && pill.secondKey !== pill.turn, "two activities: pill and bubble");
                expect(pill.split > 0.99, "the bubble has split off: " + pill.split);
                firstTurn = pill.turn;
            }, null, 4600],
            [() => {
                expect(pill.turn === firstTurn, "two activities do not take turns");
                const other = pill.secondKey;
                pill.swap();
                expect(pill.turn === other && pill.secondKey === firstTurn, "a click on the bubble swaps them");
                download(70);
                firstTurn = pill.turn;
            }, ["bar", "pill-three"]],
            [() => firstTurn = pill.turn, null, 4600],
            [() => {
                expect(pill.turn !== firstTurn, "three activities take turns");
                FileShelf.add("file:///home/u/Pictures/forest.png");
                pill.eventKind = "";
                pill.turn = "media";
                popover.openFor(pill);
            }, ["popover", "popover-music"], 1600],
            [() => {
                expect(popover.primary === "media", "the popover starts with the pill's activity: " + popover.primary);
                popover.primary = "timer";
            }, ["popover", "popover-timer"], 1400],
            [() => { popover.primary = pill.activities.find(k => k.startsWith("job")); }, ["popover", "popover-download"], 1400],
            [() => { IslandTimer.running = false; }, null, 1200],
            [() => {
                expect(popover.wantedKeys.indexOf("timer") < 0 && popover.wantedKeys.indexOf("quick") < 0, "an ended timer leaves the popover");
                reset();
            }, null, 900],
            [() => { IslandService.recordingApp = "Jitsi Meet"; IslandService.recordingSince = Date.now() - 245000; IslandService.microphoneInUse = true; FocusSession.source = focusStub; popover.openFor(pill); }, ["popover", "popover-call"], 1500],
            [() => { reset(); }, null, 600],
            [() => { music(); popover.openFor(pill); }, ["popover", "popover-single"], 1500],
            [() => { MediaPlayer.title = "A Much Longer Name of the Next Song Indeed"; MediaPlayer.artUrl = art2; popover.close(); }, ["bar", "pill-next-track"], 1200],
            [() => { MediaPlayer.available = false; }, null, 1200],
            [() => expect(!pill.shown && pill.width === 0 && !pill.visible, "the pill goes away: " + pill.width), null, 100],
        ];
        next();
    }
}
"""


def run(render, reduced):
    qml = shutil.which("qml6") or "/usr/lib/qt6/bin/qml"
    with tempfile.TemporaryDirectory() as path:
        root = Path(path)
        for name in ("runtime", "config", "cache", "home"):
            (root / name).mkdir(mode=0o700)
        design = root / "org/selvara/design"
        shutil.copytree(INSTALLED, design)
        for name in ("Tokens.qml", "Motion.qml"):
            (design / name).write_text(rewritten(( DESIGN / name).read_text()).replace('import "I18n.js" as I18n\n', ""))
        qmldir = (design / "qmldir").read_text()
        (design / "qmldir").write_text(re.sub(r"prefer .*\n", "", qmldir))
        files = stubs()
        files["org/kde/bluezqt/Manager.qml"] = (S + """QtObject {
    property QtObject headset: QtObject {
        property string address: "AA"
        property string name: "WH-1000XM5"
        property string icon: "audio-headphones"
        property QtObject battery: QtObject { property int percentage: 78 }
    }
    property var connectedDevices: [headset]
    property bool bluetoothOperational: true
    property bool bluetoothBlocked: false
    property var usableAdapter: null
}
""")
        for name, text in files.items():
            target = root / name
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_text(text)
        names = shelf.PARTS + ["TaskbarActivity", "TaskbarActivityPopover", "TaskbarActivityCard", "ActivityQueue"]
        for name in names:
            text = rewritten((QML / f"{name}.qml").read_text())
            if name == "TaskbarActivity":
                # No pointer offscreen: a stand-in for hovering the pill.
                text = text.replace("readonly property bool attended: hover.hovered", "property bool testHover: false\n    readonly property bool attended: testHover || hover.hovered")
            (root / f"{name}.qml").write_text(text)
        png(root / "art1.png", 128, (30, 110, 90), (225, 120, 60))
        png(root / "art2.png", 128, (70, 40, 130), (40, 150, 200))
        out = ""
        if render and not reduced:
            render.mkdir(parents=True, exist_ok=True)
            out = str(render)
        driver = DRIVER.replace("@OUT@", out).replace("@ART1@", (root / "art1.png").as_uri()).replace("@ART2@", (root / "art2.png").as_uri())
        driver = driver.replace("BluezQtStub.devices(); ", "")
        (root / "Test.qml").write_text(driver)
        (root / "config/selvararc").write_text("[Appearance]\nAccentColor=213,65,60\n" + ("AnimationLevel=Minimal\n" if reduced else ""))
        (root / "config/kdeglobals").write_text("[General]\nColorScheme=SelvaraOSDark\n[Icons]\nTheme=WhiteSur-dark\n"
                                                "[Colors:Window]\nBackgroundNormal=20,23,22\nForegroundNormal=240,242,241\n")
        env = {"PATH": os.environ["PATH"], "HOME": str(root / "home"), "QT_QPA_PLATFORM": "offscreen",
               "QT_QUICK_BACKEND": "software", "QT_QPA_PLATFORMTHEME": "kde", "XDG_CURRENT_DESKTOP": "KDE",
               "XDG_RUNTIME_DIR": str(root / "runtime"), "XDG_CONFIG_HOME": str(root / "config"),
               "XDG_CACHE_HOME": str(root / "cache"), "DBUS_SESSION_BUS_ADDRESS": f"unix:path={root}/no-bus",
               "QML_IMPORT_PATH": str(root), "LANG": "C.UTF-8", "QT_LOGGING_TO_CONSOLE": "1", "QT_ASSUME_STDERR_HAS_CONSOLE": "1"}
        try:
            result = subprocess.run([qml, str(root / "Test.qml")], env=env, timeout=120, text=True, check=False,
                                    stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
            output, code = result.stdout, result.returncode
        except subprocess.TimeoutExpired as late:
            output, code = (late.stdout or b"").decode(errors="replace"), -1
    problems = [line for line in output.splitlines()
                if re.search(r"Binding loop|TypeError|ReferenceError|Unable to assign|PILL_FAIL|is not a type|Cannot assign", line)]
    if code != 0 or "PILL_CHECKS_OK" not in output or problems:
        print(f"taskbar pill ({'reduced' if reduced else 'full'} motion) failed, exit {code}:")
        print("\n".join(dict.fromkeys(problems)) or "")
        print(output[-3000:])
        return 1
    return 0


def main():
    if not INSTALLED.is_dir():
        print("taskbar pill checks skipped: the design module is not installed")
        return 0
    render = Path(sys.argv[2]) if sys.argv[1:2] == ["--render"] else None
    if run(render, False) or run(None, True):
        return 1
    print("taskbar pill checks passed: states, bubble and swap, rotation from three, popover order, no QML errors")
    return 0


if __name__ == "__main__":
    sys.exit(main())
