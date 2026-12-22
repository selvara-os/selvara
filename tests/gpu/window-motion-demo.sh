#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# The window motion (packages/distro-window-motion, ADR-0400) shown once:
# a test window opens, minimises into the dock, comes back and closes.
# Runs inside the GPU test session, recorded with
#
#   build/scripts/gpu-session.sh dev distro-window-motion
#   build/scripts/gpu-session.sh demo window-motion 9 \
#       bash -c "$(cat tests/gpu/window-motion-demo.sh)"
#
# The session does not run startplasma, so the package's kwinrc is not in
# the configuration path: the test user's kwinrc turns the effect on here.
set -euo pipefail

kwriteconfig6 --file kwinrc --group Plugins --key selvara_window_motionEnabled true
kwriteconfig6 --file kwinrc --group Plugins --key scaleEnabled false
kwriteconfig6 --file kwinrc --group Plugins --key magiclampEnabled false
qdbus6 org.kde.KWin /KWin reconfigure
qdbus6 org.kde.KWin /Effects org.kde.kwin.Effects.loadEffect selvara_window_motion > /dev/null || true

dir="$(mktemp -d)"
cat > "${dir}/window.qml" <<'EOF'
import QtQuick
import QtQuick.Window

Window {
    width: 720
    height: 460
    visible: true
    title: "Motion test"
    color: "#f4f1ea"
    Grid {
        anchors.centerIn: parent
        columns: 6
        spacing: 14
        Repeater {
            model: 24
            Rectangle {
                width: 80; height: 80; radius: 12
                color: Qt.hsla(index / 24, 0.7, 0.5, 1)
                Text { anchors.centerIn: parent; text: index; font.pixelSize: 30; color: "white" }
            }
        }
    }
}
EOF

# Runs one line of KWin script on the test window.
on_window() {
    printf 'const w = workspace.stackingOrder.filter(c => c.caption === "Motion test")[0];\nif (w) { %s }\n' "$1" > "${dir}/action.js"
    local id
    id="$(qdbus6 org.kde.KWin /Scripting org.kde.kwin.Scripting.loadScript "${dir}/action.js" "motion-$RANDOM")"
    qdbus6 org.kde.KWin "/Scripting/Script${id}" org.kde.kwin.Script.run
}

qml6 "${dir}/window.qml" > /dev/null 2>&1 &
sleep 2
on_window "w.minimized = true;"
sleep 1.6
on_window "w.minimized = false; workspace.activeWindow = w;"
sleep 1.6
on_window "w.closeWindow();"
sleep 1
