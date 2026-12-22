/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts

import org.@DISTRO_ID@.design

import ShellPrivate

// The question before the weather is switched on: which service is
// contacted and what it receives. Nothing goes over the network before the
// answer is yes (Nightly 2.2).
ShellPopup {
    id: dialog

    // The user agreed, with the city typed.
    signal accepted(string city)

    function ask(screen, city) {
        targetScreen = screen;
        cityField.text = city || "";
        open();
        Qt.callLater(() => cityField.forceActiveFocus());
    }

    title: i18nc("@title", "Show the weather?")
    panelWidth: Math.min(sized(400), maxPanelWidth)
    panelHeight: Math.min(layout.implicitHeight + Tokens.spacing.l * 2, roomBelow(panelY))
    panelX: (screenWidth - panelWidth) / 2
    panelY: screenHeight * 0.28

    ColumnLayout {
        id: layout

        anchors.fill: parent
        anchors.margins: Tokens.spacing.l
        spacing: Tokens.spacing.m

        Accessible.role: Accessible.Dialog
        Accessible.name: dialog.title

        QQC2.Label {
            Layout.fillWidth: true
            text: dialog.title
            wrapMode: Text.WordWrap
            color: Tokens.color.text
            font.family: Tokens.font.family
            font.pixelSize: Tokens.font.headline
            font.weight: Tokens.font.semibold
        }
        QQC2.Label {
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
            color: Tokens.color.textSecondary
            font.family: Tokens.font.textFamily
            font.pixelSize: Tokens.font.body
            textFormat: Text.PlainText
            text: i18nc("@info", "The weather comes from Open-Meteo (open-meteo.com), a free weather website. It needs the internet. It receives the name of the city you type and, after that, the coordinates of that city. It never receives your own location. Like any website, it can see your internet address. Nothing is contacted until you press the button, and it stops when you remove the weather widget.")
        }
        QQC2.TextField {
            id: cityField
            Layout.fillWidth: true
            placeholderText: i18nc("@info:placeholder", "City name")
            Accessible.name: i18nc("@label", "City name")
            Keys.onReturnPressed: confirm.clicked()
            Keys.onEnterPressed: confirm.clicked()
        }
        RowLayout {
            Layout.alignment: Qt.AlignRight
            spacing: Tokens.spacing.s
            QQC2.Button {
                text: i18nc("@action:button", "Cancel")
                onClicked: dialog.close()
            }
            QQC2.Button {
                id: confirm
                text: i18nc("@action:button", "Show Weather")
                highlighted: true
                enabled: cityField.text.trim().length > 0
                onClicked: {
                    if (!enabled)
                        return;
                    dialog.close();
                    dialog.accepted(cityField.text.trim());
                }
            }
        }
    }
}
