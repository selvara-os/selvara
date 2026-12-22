// SPDX-FileCopyrightText: 2026 Davide
// SPDX-License-Identifier: GPL-3.0-or-later
// A plain application window for the taskbar position tests: a title and a
// colour from key=value arguments (title=Settings color=#336699).
import QtQuick
import QtQuick.Window

Window {
    id: win

    readonly property var opts: {
        const out = {};
        for (const a of Qt.application.arguments) {
            const i = a.indexOf("=");
            if (i > 0)
                out[a.substring(0, i)] = a.substring(i + 1);
        }
        return out;
    }

    title: opts.title || "Test window"
    width: Number(opts.w || 900)
    height: Number(opts.h || 560)
    color: opts.color || "#336699"
    visible: true
    visibility: opts.max === "1" ? Window.Maximized : opts.full === "1" ? Window.FullScreen : Window.Windowed

    Column {
        anchors.centerIn: parent
        spacing: 8
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            color: "white"
            font.pixelSize: 36
            text: win.title
        }
        // A pattern that shows a shift or a duplicate of the window.
        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            Repeater {
                model: 8
                Rectangle {
                    required property int index
                    width: 40
                    height: 40
                    color: Qt.hsla(index / 8, 0.8, 0.5, 1)
                }
            }
        }
    }
}
