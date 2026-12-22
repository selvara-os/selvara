/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts

import org.@DISTRO_ID@.design

import ShellPrivate

// Asks before restarting into another system of the computer once
// (ADR-0481). Restarting, shutting down and logging out have their own
// question, with a countdown (SessionDialog, Nightly 3 Block 3 item 2).
ShellPopup {
    id: dialog

    // The system's id and name ("Windows").
    property string systemId: ""
    property string systemName: ""
    // The helper refused (ADR-0481): what to do instead.
    property bool failed: false

    function askOtherSystem(newId, newName) {
        systemId = newId;
        systemName = newName;
        failed = false;
        open();
        Qt.callLater(() => confirmButton.forceActiveFocus());
    }

    readonly property var texts: ({
        title: i18nc("@title %1 is another operating system, e.g. Windows", "Restart into %1 now?", dialog.systemName),
        body: dialog.failed
            ? i18nc("@info %1 is another operating system, e.g. Windows",
                    "%1 could not be chosen for the next start. To start it, restart the computer and choose %1 in the menu the computer shows while it starts.",
                    dialog.systemName)
            : i18nc("@info %1 is another operating system, e.g. Windows",
                    "The computer starts %1 once. The time after, it starts as usual. Open applications will be closed. Unsaved work may be lost.",
                    dialog.systemName),
        action: i18nc("@action:button", "Restart")
    })

    Connections {
        target: OtherSystems
        function onRestartFailed(systemId, name) {
            if (systemId === dialog.systemId) {
                dialog.failed = true;
                dialog.open();
                Qt.callLater(() => cancelButton.forceActiveFocus());
            }
        }
    }

    title: dialog.texts.title
    panelWidth: Math.min(sized(360), maxPanelWidth)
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

        Accessible.role: Accessible.Dialog
        Accessible.name: dialog.texts.title
        Accessible.description: dialog.texts.body

        QQC2.Label {
            Layout.fillWidth: true
            opacity: titleEntrance.opacity
            transform: Translate {
                y: titleEntrance.offset
            }
            text: dialog.texts.title
            wrapMode: Text.WordWrap
            color: Tokens.color.text
            font.family: Tokens.font.family
            font.pixelSize: Tokens.font.headline
            font.weight: Tokens.font.semibold
        }
        QQC2.Label {
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
            text: dialog.texts.body
            opacity: bodyEntrance.opacity
            transform: Translate {
                y: bodyEntrance.offset
            }
            color: Tokens.color.textSecondary
            font.family: Tokens.font.textFamily
            font.pixelSize: Tokens.font.body
        }
        // The buttons only fade: they are where they are pressed.
        RowLayout {
            Layout.alignment: Qt.AlignRight
            spacing: Tokens.spacing.s
            opacity: buttonsEntrance.opacity
            QQC2.Button {
                id: cancelButton
                text: dialog.failed ? i18nc("@action:button", "Close") : i18nc("@action:button", "Cancel")
                onClicked: dialog.close()
            }
            QQC2.Button {
                id: confirmButton
                visible: !dialog.failed
                enabled: !OtherSystems.busy
                text: dialog.texts.action
                highlighted: true
                Keys.onReturnPressed: clicked()
                Keys.onEnterPressed: clicked()
                onClicked: {
                    dialog.close();
                    // The helper chooses the next start, then the restart
                    // goes the usual way.
                    OtherSystems.restartInto(dialog.systemId);
                }
            }
        }
    }
}
