#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Check Shell's actual deferred factory using offscreen windows and no socket."""

import os
from pathlib import Path
import subprocess
import tempfile


def fixture():
    root = Path(__file__).resolve().parents[2]
    shell = (root / "packages/distro-shell/src/qml/Shell.qml").read_text()
    start = shell.index("    component DeferredSurface:")
    end = shell.index("    // A panel opens on the screen", start)
    return "import QtQuick\nimport QtQuick.Window\n\nQtObject {\n    id: root\n" + shell[start:end] + """
    property int created: 0
    property int offset: 40
    property DeferredSurface panel: DeferredSurface {
        factory: Window {
            property int panelOffset: root.offset
            property int calls: 0
            Component.onCompleted: root.created += 1
        }
    }

    Component.onCompleted: Qt.callLater(() => {
        if (created !== 0 || panel.surface !== null) {
            console.error("the panel was constructed at startup");
            Qt.exit(1);
            return;
        }
        const first = panel.get();
        if (!first || created !== 1 || first.visible || first.panelOffset !== 40) {
            console.error("first construction did not produce the bound, hidden window");
            Qt.exit(1);
            return;
        }
        first.calls++;
        root.offset = 52;
        const second = panel.get();
        if (second !== first || created !== 1 || second.calls !== 1 || second.panelOffset !== 52) {
            console.error("panel identity, state or binding was lost");
            Qt.exit(1);
            return;
        }
        Qt.exit(0);
    })
}
"""


def main():
    with tempfile.TemporaryDirectory() as path:
        root = Path(path)
        runtime = root / "runtime"
        runtime.mkdir(mode=0o700)
        qml = root / "Fixture.qml"
        qml.write_text(fixture())
        env = dict(os.environ, QT_QPA_PLATFORM="offscreen", QT_QUICK_BACKEND="software",
                   XDG_RUNTIME_DIR=str(runtime), DBUS_SESSION_BUS_ADDRESS=f"unix:path={root}/no-bus")
        return subprocess.run(["/usr/lib/qt6/bin/qml", str(qml)], env=env,
                              timeout=15, check=False).returncode


if __name__ == "__main__":
    raise SystemExit(main())
