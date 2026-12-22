#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Check that the wallpaper hands off a ready image and frees the old load."""

import os
from pathlib import Path
import subprocess
import tempfile


def main():
    source = (Path(__file__).resolve().parents[2] /
              "packages/distro-shell/src/qml/CrossFadeImage.qml").read_text()
    with tempfile.TemporaryDirectory() as path:
        root = Path(path)
        runtime = root / "runtime"
        runtime.mkdir(mode=0o700)
        (root / "CrossFadeImage.qml").write_text(source.replace(
            "import org.@DISTRO_ID@.design",
            "").replace("Tokens.motion.slow", "80").replace("Tokens.motion.easing", "Easing.Linear"))
        for name, color in (("red", bytes((255, 0, 0))), ("blue", bytes((0, 0, 255)))):
            (root / (name + ".ppm")).write_bytes(b"P6\n32 24\n255\n" + color * (32 * 24))
        qml = root / "Test.qml"
        qml.write_text('''import QtQuick
import QtQuick.Window

Window {
    width: 64
    height: 48
    visible: true
    readonly property url red: Qt.resolvedUrl("red.ppm")
    readonly property url blue: Qt.resolvedUrl("blue.ppm")
    property int step: 0

    CrossFadeImage {
        id: wallpaper
        anchors.fill: parent
        source: red
    }

    Timer {
        interval: 20
        running: true
        repeat: true
        onTriggered: {
            const images = wallpaper.children;
            if (images.length !== 2)
                return Qt.exit(1);
            const current = images[0];
            const incoming = images[1];
            if (wallpaper.fading || current.status !== Image.Ready || current.source !== wallpaper.source)
                return;
            if (incoming.status !== Image.Null || incoming.opacity !== 0 || current.opacity !== 1) {
                console.error("settled wallpaper should retain one loaded image");
                return Qt.exit(1);
            }
            if (step === 3) {
                console.log("initial fade, replacement, supersession, and source-size change passed");
                return Qt.exit(0);
            }
            ++step;
            if (step === 1)
                wallpaper.source = blue;
            else if (step === 2) {
                wallpaper.source = red;
                wallpaper.source = blue;
                wallpaper.source = red;
            } else {
                wallpaper.sourceSize = Qt.size(64, 48);
            }
        }
    }

    Timer {
        interval: 5000
        running: true
        onTriggered: {
            console.error("timeout waiting for wallpaper handoff");
            Qt.exit(1);
        }
    }
}
''')
        env = dict(os.environ, QT_QPA_PLATFORM="offscreen", QT_QUICK_BACKEND="software",
                   XDG_RUNTIME_DIR=str(runtime), DBUS_SESSION_BUS_ADDRESS=f"unix:path={root}/no-bus")
        return subprocess.run(["/usr/lib/qt6/bin/qml", str(qml)], env=env,
                              timeout=10, check=False).returncode


if __name__ == "__main__":
    raise SystemExit(main())
