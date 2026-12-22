/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts

import org.@DISTRO_ID@.design

import ShellPrivate

// Asks before restarting, shutting down or logging out (ADR-0135): the
// question of ConfirmDialog, with a minute to change one's mind and the
// choice whether the windows come back at the next login (Nightly 3,
// Block 3, item 2). Escape or Cancel ends it; Return and the main button
// do what it asks now, and so does the minute running out. "Restart into
// another system" keeps the plain question of ConfirmDialog (ADR-0481).
ShellPopup {
    id: dialog

    // "restart", "shutdown" or "logout".
    property string kind: "restart"

    // How long the question waits before it acts. A minute, as on macOS,
    // and not a setting.
    readonly property int seconds: 60
    // Seconds left, counted down once a second; at 0 the action runs.
    property int left: dialog.seconds
    property bool counting: false

    readonly property var texts: ({
        restart: {
            title: i18nc("@title", "Restart now?"),
            body: i18nc("@info", "Open applications will be closed. Unsaved work may be lost."),
            action: i18nc("@action:button", "Restart")
        },
        shutdown: {
            title: i18nc("@title", "Shut down now?"),
            body: i18nc("@info", "Open applications will be closed. Unsaved work may be lost."),
            action: i18nc("@action:button", "Shut Down")
        },
        logout: {
            title: i18nc("@title", "Log out now?"),
            body: i18nc("@info", "Open applications will be closed. Unsaved work may be lost."),
            action: i18nc("@action:button", "Log Out")
        }
    })

    // The line that counts down, in seconds left.
    function countdownText(secondsLeft) {
        if (dialog.kind === "restart") {
            return i18ncp("@info:status the seconds left before the computer restarts", "Restarting in %1 second…",
                          "Restarting in %1 seconds…", secondsLeft);
        }
        if (dialog.kind === "shutdown") {
            return i18ncp("@info:status the seconds left before the computer shuts down", "Shutting down in %1 second…",
                          "Shutting down in %1 seconds…", secondsLeft);
        }
        return i18ncp("@info:status the seconds left before the session ends", "Logging out in %1 second…",
                      "Logging out in %1 seconds…", secondsLeft);
    }

    function ask(newKind) {
        kind = newKind;
        // From the choice kept at the last login or logout
        // (ksmserverrc), on by default.
        reopenBox.checked = SessionControl.reopenWindows();
        left = seconds;
        open();
        Qt.callLater(() => confirmButton.forceActiveFocus());
    }

    // Does what the question asks, now.
    function act() {
        if (!opened) {
            return;
        }
        tick.stop();
        counting = false;
        // Before the session ends, so the session manager reads the
        // choice as it starts to save.
        SessionControl.setReopenWindows(reopenBox.checked);
        close();
        if (kind === "restart") {
            SessionControl.restart();
        } else if (kind === "shutdown") {
            SessionControl.shutDown();
        } else {
            SessionControl.logOut();
        }
    }

    onOpenedChanged: {
        tick.stop();
        counting = opened;
        if (opened) {
            tick.start();
        }
    }

    // Escape (ShellPopup), Cancel or a click outside closes the question,
    // and with it the countdown.
    Timer {
        id: tick
        interval: 1000
        repeat: true
        running: false
        onTriggered: {
            if (!dialog.counting) {
                return;
            }
            dialog.left -= 1;
            if (dialog.left <= 0) {
                dialog.act();
            }
        }
    }

    title: dialog.texts[dialog.kind].title
    panelWidth: Math.min(sized(380), maxPanelWidth)
    panelHeight: Math.min(layout.implicitHeight + Tokens.spacing.l * 2, roomBelow(panelY))
    panelX: (screenWidth - panelWidth) / 2
    panelY: screenHeight * 0.3

    Entrance {
        id: titleEntrance
        trigger: dialog.openings
        order: 1
    }
    Entrance {
        id: bodyEntrance
        trigger: dialog.openings
        order: 3
    }
    Entrance {
        id: buttonsEntrance
        trigger: dialog.openings
        order: 5
    }

    ColumnLayout {
        id: layout

        anchors.fill: parent
        anchors.margins: Tokens.spacing.l
        spacing: Tokens.spacing.m

        // Return does what the question asks, whatever inside it has the
        // keyboard.
        Keys.onReturnPressed: dialog.act()
        Keys.onEnterPressed: dialog.act()

        Accessible.role: Accessible.Dialog
        Accessible.name: dialog.texts[dialog.kind].title
        Accessible.description: dialog.texts[dialog.kind].body

        QQC2.Label {
            Layout.fillWidth: true
            opacity: titleEntrance.opacity
            transform: Translate {
                y: titleEntrance.offset
            }
            text: dialog.texts[dialog.kind].title
            wrapMode: Text.WordWrap
            color: Tokens.color.text
            font.family: Tokens.font.family
            font.pixelSize: Tokens.font.headline
            font.weight: Tokens.font.semibold
            Accessible.role: Accessible.Heading
        }
        QQC2.Label {
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
            opacity: bodyEntrance.opacity
            transform: Translate {
                y: bodyEntrance.offset
            }
            text: dialog.texts[dialog.kind].body
            color: Tokens.color.textSecondary
            font.family: Tokens.font.textFamily
            font.pixelSize: Tokens.font.body
        }
        // Fades in with the question; a screen reader is not told the
        // number every second.
        QQC2.Label {
            id: countdown
            Layout.fillWidth: true
            Layout.topMargin: Tokens.spacing.xs
            text: dialog.countdownText(Math.max(0, dialog.left))
            color: Tokens.color.textSecondary
            font.family: Tokens.font.data
            font.pixelSize: Tokens.font.footnote
            font.features: Tokens.font.tabular
            opacity: dialog.counting ? 1 : 0
            Spring on opacity {
                preset: Motion.micro
                reduced: Spring.Fade
            }
            Accessible.ignored: true
        }
        QQC2.CheckBox {
            id: reopenBox
            Layout.fillWidth: true
            Layout.topMargin: Tokens.spacing.xs
            text: i18nc("@option:check", "Reopen windows when logging back in")
            Accessible.name: text
            // Kept as soon as it is chosen, so it is the same the next
            // time, and only when the person clicks it, not when the
            // question is filled from the stored choice.
            onClicked: SessionControl.setReopenWindows(checked)
        }
        // The buttons only fade: they are where they are pressed.
        RowLayout {
            Layout.alignment: Qt.AlignRight
            Layout.topMargin: Tokens.spacing.s
            spacing: Tokens.spacing.s
            opacity: buttonsEntrance.opacity
            QQC2.Button {
                id: cancelButton
                text: i18nc("@action:button", "Cancel")
                onClicked: dialog.close()
            }
            QQC2.Button {
                id: confirmButton
                text: dialog.texts[dialog.kind].action
                highlighted: true
                Keys.onReturnPressed: clicked()
                Keys.onEnterPressed: clicked()
                onClicked: dialog.act()
            }
        }
    }
}
