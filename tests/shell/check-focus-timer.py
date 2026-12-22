#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Check the Focus (Pomodoro) mode of the desktop Timer widget.

Runs the real TimerWidget.qml under qml6, with stubs for the design tokens,
the translations and the notification. Four focus cycles are driven to the
end of each phase, the lengths are changed while a phase waits, and the mode
is switched back to the plain countdown, which must behave as before.
"""

import json
from pathlib import Path
import os
import re
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / "packages/distro-shell/src/qml/TimerWidget.qml"

# The notifications of one full cycle, in order: four focus sessions, each
# followed by a break, the fourth break a long one, then the long break ends.
EXPECTED_NOTIFICATIONS = [
    ["Focus complete", "Time for a break of 1 minutes."],
    ["Break is over", "Time to focus for 2 minutes."],
    ["Focus complete", "Time for a break of 1 minutes."],
    ["Break is over", "Time to focus for 2 minutes."],
    ["Focus complete", "Time for a break of 1 minutes."],
    ["Break is over", "Time to focus for 2 minutes."],
    ["Focus complete", "Time for a long break of 3 minutes."],
    ["Break is over", "Time to focus for 2 minutes."],
]

TOKENS = """import QtQuick

QtObject {
    readonly property QtObject spacing: QtObject {
        readonly property int xs: 4
        readonly property int s: 8
        readonly property int m: 12
        readonly property int xl: 32
    }
    readonly property QtObject font: QtObject {
        readonly property int title: 20
        readonly property int clock: 64
        readonly property int caption: 12
        readonly property int light: 300
        readonly property int medium: 500
        readonly property string data: "monospace"
        readonly property string textFamily: "sans-serif"
        readonly property var tabular: ({ "tnum": 1 })
    }
    readonly property QtObject color: QtObject {
        readonly property color text: "white"
        readonly property color textSecondary: "grey"
        readonly property color accent: "teal"
        readonly property color control: "darkgrey"
    }
    readonly property QtObject radius: QtObject {
        readonly property int pill: 2
    }
    readonly property QtObject motion: QtObject {
        readonly property bool enabled: false
        readonly property int normal: 100
        readonly property var easing: Easing.OutCubic
    }
    readonly property QtObject size: QtObject {
        readonly property int iconSmall: 16
    }
}
"""

I18N_JS = """function format(text, args) {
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
    return format(count === 1 ? singular : plural, Array.prototype.slice.call(arguments, 4));
}
"""

DRIVER = """import QtQuick

Item {
    id: host
    width: 320
    height: 240

    function expect(condition, message) {
        if (!condition) {
            console.log("FOCUS_FAIL " + message);
            Qt.exit(1);
        }
    }
    // Reads the clock as if the phase had run out.
    function endPhase() {
        timer.ends = Date.now() - 1000;
        timer.refresh();
    }

    TimerWidget {
        id: timer
        width: 300
        height: 220
        settings: ({ mode: "focus", workMinutes: "2", breakMinutes: "1", longBreakMinutes: "3" })
        onSettingChanged: (key, value) => {
            const next = Object.assign({}, timer.settings);
            next[key] = value;
            timer.settings = next;
        }
    }

    Timer {
        interval: 50
        running: true
        onTriggered: {
            host.expect(timer.focusOn, "Focus is on from the settings");
            host.expect(timer.length === 120 && timer.remaining === 120, "the first focus session is the work length");
            host.expect(timer.phaseText() === "Focus, session 1 of 4", "the first phase line");

            // Four focus sessions; the fourth break is the long one.
            const phases = [1, 0, 1, 0, 1, 0, 2, 0];
            const lengths = [60, 120, 60, 120, 60, 120, 180, 120];
            for (let i = 0; i < phases.length; ++i) {
                timer.start();
                host.expect(timer.running && !timer.finished, "phase " + i + " runs");
                host.endPhase();
                host.expect(!timer.running && timer.finished, "phase " + i + " ends and waits for Start");
                host.expect(timer.phase === phases[i], "phase " + i + " goes to phase " + phases[i]);
                host.expect(timer.remaining === lengths[i], "phase " + i + " has length " + lengths[i]);
            }
            host.expect(timer.sessions === 4, "four focus sessions were counted");
            host.expect(timer.phaseText() === "Focus, session 1 of 4", "a new cycle starts at session 1");

            // A waiting phase follows a change of its length.
            timer.addMinutes(1);
            host.expect(timer.settings.workMinutes === "3" && timer.remaining === 180, "the waiting focus session follows its new length");
            timer.addMinutes(-1);
            host.expect(timer.remaining === 120, "the length goes back");
            timer.reset();
            host.expect(!timer.running && !timer.finished && timer.remaining === 120, "reset puts the focus session back");

            // Mode cannot change while running.
            timer.start();
            host.expect(!timer.settingsRows()[1].enabled, "the Focus row is disabled while running");
            timer.settingsRows()[1].run();
            host.expect(timer.focusOn && timer.running, "no switch of mode while running");
            timer.reset();

            // Focus off: the countdown is the plain Timer again.
            timer.settingsRows()[1].run();
            host.expect(!timer.focusOn && !timer.settingsRows()[1].checked, "Focus is off");
            host.expect(timer.length === 300 && timer.remaining === 300, "the countdown keeps its own length");
            timer.start();
            host.endPhase();
            host.expect(timer.finished && !timer.running && timer.remaining === 0, "the countdown ends as before");
            host.expect(timer.phase === 0, "the countdown does not move through phases");

            // Focus on again starts from the first session.
            timer.settingsRows()[1].run();
            host.expect(timer.focusOn && !timer.finished && timer.remaining === 120, "Focus starts again from session 1");
            console.log("FOCUS_CHECKS_OK");
            Qt.exit(0);
        }
    }
}
"""


def widget_source(text):
    # Keep the imports that need the shell and the design module out of the
    # test; their stand-ins sit next to the copy of the widget.
    lines = [line for line in text.splitlines()
             if not line.startswith(("import org.kde.kirigami", "import org.@DISTRO_ID@.design", "import ShellPrivate",
                                    "import ShellQml"))]
    text = "\n".join(lines) + "\n"
    notify = "IslandTimer.announce(title, body);"
    if text.count(notify) != 1:
        raise SystemExit("announce call not found once in TimerWidget.qml")
    text = text.replace(notify, 'console.log("FOCUS_ANNOUNCE " + JSON.stringify([title, body]));')
    # The bell icon comes from Kirigami, which the test does not load.
    text, icons = re.subn(r"Kirigami\.Icon \{[^}]*\}\n", "", text)
    if icons != 1:
        raise SystemExit("expected one Kirigami.Icon in TimerWidget.qml")
    text, _ = re.subn(r"\b(i18ncp|i18nc|i18n)\(", r"I18n.\1(", text)
    if text.count("import QtQuick\n") < 1:
        raise SystemExit("import QtQuick not found in TimerWidget.qml")
    return text.replace("import QtQuick\n", 'import QtQuick\nimport "i18n.js" as I18n\n', 1)


def main():
    qml = shutil.which("qml6") or "/usr/lib/qt6/bin/qml"
    with tempfile.TemporaryDirectory() as path:
        root = Path(path)
        runtime = root / "runtime"
        runtime.mkdir(mode=0o700)
        # The real singleton of the session under way, beside the widget.
        (root / "FocusSession.qml").write_text(SOURCE.with_name("FocusSession.qml").read_text())
        (root / "qmldir").write_text("singleton FocusSession 1.0 FocusSession.qml\n")
        (root / "TimerWidget.qml").write_text(widget_source(SOURCE.read_text()))
        (root / "Tokens.qml").write_text(TOKENS)
        # The shell's header and pill button, as far as the driver needs.
        (root / "WidgetHeader.qml").write_text("import QtQuick\nItem { property string iconName; property string title }\n")
        (root / "ShellButton.qml").write_text("import QtQuick\nItem { property bool primary; property string iconName; property string label; "
                                              "property string text; signal clicked() }\n")
        (root / "i18n.js").write_text(I18N_JS)
        (root / "Test.qml").write_text(DRIVER)
        env = dict(os.environ, QT_QPA_PLATFORM="offscreen", QT_QUICK_BACKEND="software",
                   XDG_RUNTIME_DIR=str(runtime), DBUS_SESSION_BUS_ADDRESS=f"unix:path={root}/no-bus")
        result = subprocess.run([qml, str(root / "Test.qml")], env=env, timeout=30,
                                capture_output=True, text=True, check=False)
    output = result.stdout + result.stderr
    if "FOCUS_CHECKS_OK" not in output or result.returncode != 0:
        failure = re.findall(r"FOCUS_FAIL (.*)", output)
        print("focus timer checks failed:", failure[0] if failure else output[-2000:])
        return 1
    notified = [json.loads(found) for found in re.findall(r"FOCUS_ANNOUNCE (\[.*\])", output)]
    if notified != EXPECTED_NOTIFICATIONS:
        print("unexpected notifications:", notified)
        return 1
    print("focus timer checks passed: cycle, long break, length changes, mode switch, notifications")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
