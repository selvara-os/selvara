/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts

import org.@DISTRO_ID@.design

import ShellPrivate

// Asks before the Trash of the desktop is emptied, since that cannot be
// undone. Cancel has the keyboard when it opens.
ShellPopup {
    id: question

    function ask(screen) {
        if (screen) {
            targetScreen = screen;
        }
        open();
        Qt.callLater(() => cancelButton.forceActiveFocus());
    }

    title: i18nc("@title", "Empty the Trash?")
    panelWidth: Math.min(sized(360), maxPanelWidth)
    panelHeight: Math.min(layout.implicitHeight + Tokens.spacing.l * 2, roomBelow(panelY))
    panelX: (screenWidth - panelWidth) / 2
    panelY: screenHeight * 0.3

    ColumnLayout {
        id: layout

        anchors.fill: parent
        anchors.margins: Tokens.spacing.l
        spacing: Tokens.spacing.m

        Accessible.role: Accessible.Dialog
        Accessible.name: question.title
        Accessible.description: body.text

        QQC2.Label {
            Layout.fillWidth: true
            text: question.title
            wrapMode: Text.WordWrap
            color: Tokens.color.text
            font.family: Tokens.font.family
            font.pixelSize: Tokens.font.headline
            font.weight: Tokens.font.semibold
        }
        QQC2.Label {
            id: body
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
            text: i18nc("@info", "Everything in the Trash is deleted for good. This cannot be undone.")
            color: Tokens.color.textSecondary
            font.family: Tokens.font.textFamily
            font.pixelSize: Tokens.font.body
        }
        RowLayout {
            Layout.alignment: Qt.AlignRight
            spacing: Tokens.spacing.s

            QQC2.Button {
                id: cancelButton
                text: i18nc("@action:button", "Cancel")
                Keys.onReturnPressed: clicked()
                Keys.onEnterPressed: clicked()
                onClicked: question.close()
            }
            QQC2.Button {
                text: i18nc("@action:button", "Empty Trash")
                highlighted: true
                Keys.onReturnPressed: clicked()
                Keys.onEnterPressed: clicked()
                onClicked: {
                    question.close();
                    DesktopFiles.emptyTrash();
                }
            }
        }
    }
}
