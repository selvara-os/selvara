#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Exercise the production shared app grid offscreen and check its geometry.

The grid (AppGrid.qml, used by Spotlight's Applications mode) is placed in a
panel of the size Spotlight gives it. The check fails when a row of the grid
is cut by the panel, when a whole row fits in the room left under the grid,
or when the last category chip cannot be reached.
"""

import argparse
import os
from pathlib import Path
import re
import subprocess
import tempfile


ROOT = Path(__file__).resolve().parents[2]
SHELL_QML = ROOT / "packages/distro-shell/src/qml"

TOKENS = """pragma Singleton
import QtQuick

QtObject {
    readonly property QtObject color: QtObject {
        readonly property color text: "#f2f2f2"
        readonly property color textOnAccent: "#ffffff"
        readonly property color textSecondary: "#b0b0b0"
        readonly property color separator: "#404040"
        readonly property color selectionTint: "#334466"
        readonly property color controlHover: "#333333"
        readonly property color accent: "#d5413c"
    }
    readonly property QtObject motion: QtObject {
        readonly property int fast: 0
    }
    readonly property QtObject spacing: QtObject {
        readonly property int xs: 4
        readonly property int s: 8
        readonly property int m: 12
        readonly property int l: 16
        readonly property int xxl: 32
    }
    readonly property QtObject radius: QtObject {
        readonly property int l: 12
    }
    readonly property QtObject font: QtObject {
        readonly property string family: "Geist"
        readonly property int caption: 12
        readonly property int footnote: 13
        readonly property int semibold: 600
        readonly property int medium: 500
    }
    readonly property QtObject size: QtObject {
        readonly property int appGridIcon: 72
        readonly property int appGridCell: 132
    }
}
"""

TILE = """import QtQuick

Item {
    property string name: ""
    property string iconName: ""
    property string desktopId: ""
    property bool current: false
    property int iconSize: 72
    property int order: 0
    property int arrival: 0
    function enter() {}
    property bool dragging: false
    signal activated()
    signal launchedFromMenu()

    Rectangle {
        anchors.fill: parent
        anchors.margins: 4
        color: "#345"
    }
    Text {
        anchors.centerIn: parent
        width: parent.width - 8
        wrapMode: Text.Wrap
        maximumLineCount: 2
        text: name
        color: "white"
    }
}
"""

HARNESS = """import QtQuick
import QtQuick.Layouts

Item {
    id: root
    width: __WIDTH__
    height: __PANEL__

    property var failures: []
    function check(ok, message) {
        if (!ok)
            failures.push(message);
    }

    ListModel {
        id: appList
        Component.onCompleted: {
            for (let i = 0; i < __APPS__; ++i)
                append({ desktopId: "app" + i + ".desktop", name: "Application " + i, iconName: "" });
        }
    }

    QtObject {
        id: fakeModel
        property string filterText: ""
        property string filterCategory: ""
        property var categories: __CATEGORIES__
        property ListModel apps: appList
        function application(id) {
            return { desktopId: id, name: id, iconName: "" };
        }
        function launch(id) {}
    }

    Rectangle {
        id: panel
        width: root.width
        // Opens empty and grows, as the panel does on screen.
        height: 0
        color: "#101010"
        Timer {
            interval: 50
            running: true
            onTriggered: panel.height = root.height
        }

        AppGrid {
            id: appGrid
            anchors.fill: parent
            anchors.margins: Tokens.spacing.l
            appsModel: fakeModel
        }
    }

    Timer {
        interval: 400
        running: true
        onTriggered: {
            const cell = Tokens.size.appGridCell;
            const grid = appGrid.grid;
            const holder = grid.parent;
            const panelBottom = panel.height;
            const gridBottom = grid.mapToItem(panel, 0, grid.height).y;

            check(gridBottom <= panelBottom + 0.5,
                  "grid extends " + (gridBottom - panelBottom) + " px below the panel");
            check(grid.height % cell === 0 || grid.height < cell,
                  "grid height " + grid.height + " is not a whole number of rows");
            check(holder.height - grid.height < cell || grid.height >= cell,
                  "empty room of " + (holder.height - grid.height) + " px below the grid");

            const chips = appGrid.children[0];
            const row = chips.contentItem.children[0];
            const buttons = row.children.filter(c => c.checkable === true);
            check(buttons.length === __CATEGORIES_COUNT__ + 1, "expected " + (__CATEGORIES_COUNT__ + 1) + " chips, found " + buttons.length);
            if (buttons.length > 0) {
                const last = buttons[buttons.length - 1];
                check(chips.contentWidth >= last.x + last.width - 0.5,
                      "last category chip ends at " + (last.x + last.width) + ", content width " + chips.contentWidth);
                check(last.width >= last.implicitWidth - 0.5,
                      "last category chip is narrower than its label");
            }

            // The height Search gives the grid: whole rows, no empty band.
            const columns = Math.max(1, Math.floor(grid.width / cell));
            const fitted = appGrid.fittedHeight;
            const header = holder.y;
            const rows = (fitted - header) / cell;
            check(Math.abs(rows - Math.round(rows)) < 0.01 && rows >= 1,
                  "fitted height " + fitted + " is not header plus whole rows");
            check(rows <= Math.max(1, Math.ceil(__APPS__ / columns)), "fitted height has an empty row");

            for (let i = 0; i < failures.length; ++i)
                console.log("FAIL " + failures[i]);
            if (failures.length === 0)
                console.log("app grid geometry ok: grid " + grid.height + " px in holder " + holder.height + " px");
            Qt.exit(failures.length === 0 ? 0 : 1);
        }
    }
}
"""


def fixture(directory, args):
    text = (SHELL_QML / "AppGrid.qml").read_text()
    text = re.sub(r"^import org\.\S+\n", "", text, flags=re.M)
    text = re.sub(r"^import ShellPrivate\n", "", text, flags=re.M)
    text = re.sub(r'i18nc\("[^"]*", ("[^"]*")\)', r"\1", text)
    text = text.replace("model: appGrid.appsModel\n", "model: appGrid.appsModel.apps\n")
    text = text.replace("Settings.launchers", "FixtureSettings.launchers")
    (directory / "AppGrid.qml").write_text(text)
    (directory / "Tokens.qml").write_text(TOKENS)
    (directory / "qmldir").write_text("singleton Tokens 1.0 Tokens.qml\nsingleton FixtureSettings 1.0 FixtureSettings.qml\n"
                                      "singleton Motion 1.0 Motion.qml\nSpring 1.0 Spring.qml\n")
    (directory / "Motion.qml").write_text(
        "pragma Singleton\nimport QtQuick\n\nQtObject {\n    property bool reduced: true\n    property var micro: null\n}\n")
    (directory / "Spring.qml").write_text("import QtQuick\n\nBehavior {\n    property var preset\n    enabled: false\n}\n")
    (directory / "AppTile.qml").write_text(TILE)
    favorites = ",".join('"applications:app%d.desktop"' % i for i in range(args.favorites))
    (directory / "FixtureSettings.qml").write_text(
        "pragma Singleton\nimport QtQuick\n\nQtObject {\n    property var launchers: [%s]\n}\n" % favorites)
    categories = ",".join('{ id: "c%d", name: "Category %d" }' % (i, i) for i in range(args.categories))
    harness = (HARNESS.replace("__WIDTH__", str(args.width))
               .replace("__PANEL__", str(args.panel))
               .replace("__APPS__", str(args.apps))
               .replace("__CATEGORIES__", "[%s]" % categories)
               .replace("__CATEGORIES_COUNT__", str(args.categories)))
    (directory / "Harness.qml").write_text(harness)


# Panel heights cover the Spotlight range (its results panel is capped at 520
# logical pixels and shrinks on short screens), with and without favorites.
MATRIX = [
    # (width, panel, apps, favorites, categories)
    (688, 260, 12, 3, 6),
    (688, 300, 2, 9, 6),
    (688, 360, 12, 9, 6),
    (420, 360, 2, 3, 6),
    (688, 488, 12, 3, 6),
    (688, 520, 12, 9, 6),
    (420, 520, 2, 3, 6),
    (320, 392, 12, 9, 12),
    (420, 420, 40, 0, 20),
]


def run_case(qml, case):
    width, panel, apps, favorites, categories = case
    args = argparse.Namespace(width=width, panel=panel, apps=apps,
                              favorites=favorites, categories=categories)
    with tempfile.TemporaryDirectory() as directory:
        tmp = Path(directory)
        runtime = tmp / "runtime"
        runtime.mkdir(mode=0o700)
        fixture(tmp, args)
        env = dict(os.environ, QT_QPA_PLATFORM="offscreen", QT_QUICK_BACKEND="software",
                   XDG_RUNTIME_DIR=str(runtime))
        result = subprocess.run([qml, str(tmp / "Harness.qml")], env=env,
                                timeout=60, check=False, capture_output=True, text=True)
    output = (result.stdout + result.stderr).strip()
    ok = result.returncode == 0 and "app grid geometry ok" in output and "Error" not in output and "Binding loop" not in output
    return ok, output


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--qml", default="/usr/lib/qt6/bin/qml")
    parser.add_argument("--width", type=int)
    parser.add_argument("--panel", type=int)
    parser.add_argument("--apps", type=int, default=20)
    parser.add_argument("--favorites", type=int, default=0)
    parser.add_argument("--categories", type=int, default=6)
    args = parser.parse_args()
    if args.width is not None and args.panel is not None:
        cases = [(args.width, args.panel, args.apps, args.favorites, args.categories)]
    else:
        cases = MATRIX
    failed = 0
    for case in cases:
        ok, output = run_case(args.qml, case)
        print("%s %s" % ("PASS" if ok else "FAIL", case))
        if not ok:
            failed += 1
            print(output)
    return 1 if failed else 0


if __name__ == "__main__":
    raise SystemExit(main())
