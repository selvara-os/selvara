#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Exercise the production history strip offscreen with synthetic CPU readings."""

import argparse
import os
from pathlib import Path
import subprocess
import tempfile


def fixture(source):
    text = source.read_text()
    start = text.index("        Item {\n            id: strip")
    end = text.index("\n        Meter {", start)
    strip = "\n".join(
        line.replace("Tokens.", "tokens.")
        for line in text[start:end].splitlines()
        if not line.lstrip().startswith("Layout.")
    )
    strip = strip.replace("id: strip", "id: strip\n            width: 300\n            height: 20", 1)
    strip = strip.replace("Repeater {", """Repeater {
                id: bars
                onItemAdded: root.allocations++""", 1)
    return """import QtQuick

Item {
    id: root
    property bool showHistory: true
    property var history: []
    property int allocations: 0

    QtObject {
        id: tokens
        property var spacing: ({hair: 1})
        property var color: ({destructive: "#ff0000", accent: "#0000ff"})
    }
""" + strip + """
    function check(condition, message) {
        if (!condition)
            throw new Error(message);
    }

    function verify() {
        check(bars.count === history.length, "wrong bar count");
        check(strip.visible === (showHistory && history.length > 1), "wrong visibility");
        for (let i = 0; i < bars.count; ++i) {
            const bar = bars.itemAt(i);
            const expected = Math.max(2, 20 * Math.max(0.08, Math.min(1, history[i] / 100)));
            check(bar.x === 10 * i && bar.y === 20 - expected && bar.width === 9
                && bar.height === expected && bar.radius === 1 && bar.opacity === 0.55
                && bar.color.toString() === (history[i] >= 85 ? "#ff0000" : "#0000ff"),
                "unexpected bar geometry or color at index " + i);
        }
    }

    Component.onCompleted: Qt.callLater(() => {
        try {
            for (let count = 0; count <= 30; ++count) {
                history = Array.from({length: count}, (_, i) => i * 4);
                verify();
            }
            const before = allocations;
            for (let i = 0; i < 120; ++i) {
                history = history.slice(1).concat(i % 101);
                verify();
            }
            const steady = allocations - before;
            showHistory = false;
            verify();
            showHistory = true;
            verify();
            history = [];
            verify();
            console.log("Steady state: " + steady + " delegates / 120 updates");
            Qt.exit(EXPECT_MAX >= 0 && steady > EXPECT_MAX ? 1 : 0);
        } catch (error) {
            console.error(error);
            Qt.exit(1);
        }
    })
}
"""


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--qml", default="/usr/lib/qt6/bin/qml")
    parser.add_argument("--source", type=Path, default=(
        Path(__file__).resolve().parents[2] /
        "packages/distro-shell/src/qml/SystemMonitorWidget.qml"))
    parser.add_argument("--max-allocations", type=int, default=0,
                        help="steady-state delegate allocation limit, or -1 to report only")
    args = parser.parse_args()
    with tempfile.TemporaryDirectory() as directory:
        tmp = Path(directory)
        runtime = tmp / "runtime"
        runtime.mkdir(mode=0o700)
        qml = tmp / "Strip.qml"
        qml.write_text(fixture(args.source).replace("EXPECT_MAX", f"({args.max_allocations})"))
        env = dict(os.environ, QT_QPA_PLATFORM="offscreen", QT_QUICK_BACKEND="software",
                   XDG_RUNTIME_DIR=str(runtime))
        return subprocess.run([args.qml, str(qml)], env=env, timeout=15, check=False).returncode


if __name__ == "__main__":
    raise SystemExit(main())
