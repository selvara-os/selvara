// SPDX-FileCopyrightText: 2026 Davide
// SPDX-License-Identifier: GPL-3.0-or-later
// A test client for the tiling tests: one window (and a dialog on demand)
// whose behaviour comes from key=value arguments after "--", run with the
// qml tool on Wayland or on X11 (QT_QPA_PLATFORM). Software rendering.
//   qml client.qml -- title=TT\ one kind=normal w=640 h=400 minw=300 minh=200 color=#4a90d9 dialog=modal
// kinds: normal, fixed (not resizable), tool, splash, popup, fullscreen,
// maximized, insist (asks for another size after each one it is given).
import QtQuick
import QtQuick.Window

Window {
    id: win

    property var opts: {
        const out = {};
        for (const a of Qt.application.arguments) {
            const i = a.indexOf("=");
            if (i > 0) {
                out[a.substring(0, i)] = a.substring(i + 1);
            }
        }
        return out;
    }
    function opt(name, fallback) {
        return opts[name] === undefined ? fallback : opts[name];
    }
    readonly property string kind: opt("kind", "normal")

    title: opt("title", "TT window")
    width: Number(opt("w", "640"))
    height: Number(opt("h", "400"))
    minimumWidth: Number(opt("minw", "0"))
    minimumHeight: Number(opt("minh", "0"))
    maximumWidth: kind === "fixed" ? Number(opt("w", "640")) : 16777215
    maximumHeight: kind === "fixed" ? Number(opt("h", "400")) : 16777215
    color: opt("color", "#4a90d9")
    flags: kind === "tool" ? Qt.Tool : kind === "splash" ? Qt.SplashScreen : kind === "popup" ? Qt.Popup : Qt.Window
    visibility: kind === "fullscreen" ? Window.FullScreen : kind === "maximized" ? Window.Maximized : Window.Windowed

    Text {
        anchors.centerIn: parent
        color: "white"
        font.pixelSize: 28
        text: win.title.replace("TT ", "") + "\n" + Math.round(win.width) + "x" + Math.round(win.height)
        horizontalAlignment: Text.AlignHCenter
    }

    property int asked: 0
    onWidthChanged: insist.restart()
    Timer {
        id: insist
        interval: 120
        onTriggered: {
            if (win.kind === "insist" && win.asked < Number(win.opt("insists", "6"))) {
                win.asked += 1;
                win.width = 500 + win.asked * 10;
                win.height = 330;
            }
        }
    }

    Window {
        title: win.title + " dialog"
        transientParent: win
        modality: win.opt("dialog", "") === "modal" ? Qt.WindowModal : Qt.NonModal
        flags: Qt.Dialog
        width: 360
        height: 200
        color: "#c0504d"
        visible: win.opt("dialog", "") !== ""
    }
}
