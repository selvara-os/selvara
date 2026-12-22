// SPDX-FileCopyrightText: 2026 Davide
// SPDX-License-Identifier: GPL-3.0-or-later
//
// The shell's real system menu and confirmation (SystemMenu.qml,
// ConfirmDialog.qml from /shellqml) for the pictures of "Restart into
// Windows" (ADR-0483), over a stand-in desktop. The first argument is
// menu, confirm or failed; "systems=efi-0003:Windows" gives the other
// systems (tests/restart-other/qml/ShellPrivate/OtherSystems.qml). Prints
// "PANEL x y width height surfaceX surfaceY" of the open popup for
// compose.py. Run by shots.sh.
import QtQuick
import QtQuick.Window
import org.selvara.design
import "file:///shellqml"
import ShellPrivate

Window {
    id: host

    width: 1366
    height: 768
    visible: true
    color: Tokens.dark ? "#22302c" : "#c4d3ce"

    readonly property string mode: Qt.application.arguments.indexOf("confirm") >= 0 ? "confirm"
        : Qt.application.arguments.indexOf("failed") >= 0 ? "failed" : "menu"

    // The top bar's strip.
    Rectangle {
        width: parent.width
        height: 32
        color: Qt.alpha(Tokens.color.text, 0.08)
    }

    SystemMenu {
        id: menu
        topOffset: 32
    }
    ConfirmDialog {
        id: confirm
    }

    function report(popup) {
        console.log("PANEL", popup.panelX, popup.panelY, popup.panelWidth, popup.panelHeight, popup.surface.x, popup.surface.y);
    }

    Timer {
        interval: 300
        running: true
        onTriggered: {
            if (host.mode === "menu") {
                menu.open();
                host.report(menu);
            } else {
                confirm.askOtherSystem(OtherSystems.systems[0].id, OtherSystems.systems[0].name);
                if (host.mode === "failed")
                    OtherSystems.restartFailed(OtherSystems.systems[0].id, OtherSystems.systems[0].name);
                host.report(confirm);
            }
        }
    }
    Timer {
        interval: 1500
        running: true
        onTriggered: host.report(host.mode === "menu" ? menu : confirm)
    }
}
