#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Check that Panorama keeps the titles under its windows above the taskbar.

The windows are arranged by the real layout.js in the area PanoramaScreen.qml
leaves for them; the title under every cell must end above the room the bar
reserves, and rows must not run into each other's titles.
"""

import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile

UI = Path(__file__).resolve().parents[2] / "packages/distro-panorama/effect/contents/ui"

HARNESS = """import QtQuick
import "layout.js" as Layout

QtObject {
    Component.onCompleted: {
        const theme = { s: __S__, l: __L__, xl: __XL__, xxl: __XXL__, label: __LABEL__ };
        const label = theme.label + theme.s;
        let failures = 0;
        for (const screen of [[1920, 1080], [1366, 768], [1280, 720], [2560, 1440]]) {
            for (const inset of [57, 69]) {
                for (const count of [1, 2, 3, 5, 9, 14]) {
                    const top = 220;
                    const bottom = Math.max(theme.xxl * 2, inset + label + theme.xl);
                    const width = screen[0] - theme.xxl * 4;
                    const height = screen[1] - top - bottom;
                    const list = [];
                    for (let i = 0; i < count; ++i)
                        list.push({ key: "w" + i, x: i * 40, y: i * 20, width: screen[0], height: screen[1] - inset });
                    const cells = Object.values(Layout.arrange(list, width, height, label + theme.l));
                    for (const a of cells) {
                        const end = top + a.y + a.height + label;
                        if (end > screen[1] - inset - 12) {
                            console.log("FAIL title under the bar", screen, inset, count, end);
                            ++failures;
                        }
                        for (const b of cells) {
                            if (b.y > a.y + a.height / 2 && b.x < a.x + a.width && a.x < b.x + b.width && b.y < a.y + a.height + label - 1) {
                                console.log("FAIL title under the next row", screen, count);
                                ++failures;
                            }
                        }
                    }
                }
            }
        }
        console.log(failures === 0 ? "panorama titles: ok" : "panorama titles: " + failures + " failures");
        Qt.exit(failures === 0 ? 0 : 1);
    }
}
"""


def main():
    theme = (UI / "Theme.qml").read_text()
    screen = (UI / "PanoramaScreen.qml").read_text()
    # The formulas the harness repeats must be the ones Panorama uses.
    for formula in ("screenView.insetBottom + screenView.tileLabelHeight + screenView.theme.spacingXl",
                    "tileLabelHeight + theme.spacingL",
                    "theme.windowLabelHeight + theme.spacingS"):
        if formula not in screen:
            sys.exit(f"PanoramaScreen.qml no longer has: {formula}")

    def value(name):
        return re.search(rf"property int {name}: (\d+)", theme).group(1)

    text = HARNESS
    for token, name in (("__S__", "spacingS"), ("__L__", "spacingL"), ("__XL__", "spacingXl"),
                        ("__XXL__", "spacingXxl"), ("__LABEL__", "windowLabelHeight")):
        text = text.replace(token, value(name))
    qml = shutil.which("qml6") or "/usr/lib/qt6/bin/qml"
    with tempfile.TemporaryDirectory() as directory:
        tmp = Path(directory)
        shutil.copy(UI / "layout.js", tmp / "layout.js")
        (tmp / "Harness.qml").write_text(text)
        result = subprocess.run([qml, str(tmp / "Harness.qml")], capture_output=True, text=True, timeout=60,
                                env=dict(os.environ, QT_QPA_PLATFORM="offscreen"), check=False)
    print((result.stdout + result.stderr).strip()[-2000:])
    return result.returncode


if __name__ == "__main__":
    sys.exit(main())
