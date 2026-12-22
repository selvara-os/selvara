// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts

import org.@DISTRO_ID@.design

// A choice shown as a card: a preview, a label and an optional note,
// ringed in the accent colour when chosen.
QQC2.AbstractButton {
    id: card

    property bool chosen: false
    property string note: ""
    default property alias preview: previewArea.data

    implicitWidth: 220
    // Cards of one row line up at the top, whatever their notes wrap to.
    Layout.alignment: Qt.AlignTop
    implicitHeight: column.implicitHeight
    focusPolicy: Qt.StrongFocus
    hoverEnabled: true
    Keys.onReturnPressed: clicked()
    Keys.onSpacePressed: clicked()

    Accessible.role: Accessible.RadioButton
    Accessible.name: text
    Accessible.description: note
    Accessible.checkable: true
    Accessible.checked: chosen

    contentItem: ColumnLayout {
        id: column
        spacing: Tokens.spacing.s

        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 130
            radius: Tokens.radius.l
            color: Tokens.color.control
            border.width: card.chosen ? 3 : (card.visualFocus ? 2 : 1)
            border.color: card.chosen ? Tokens.color.accent : (card.visualFocus ? Tokens.color.focusRing : Tokens.color.border)

            Item {
                id: previewArea
                anchors.fill: parent
                anchors.margins: Tokens.spacing.m
            }
        }
        QQC2.Label {
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
            text: card.text
            color: Tokens.color.text
            font.family: Tokens.font.family
            font.pixelSize: Tokens.font.body
            font.weight: card.chosen ? Tokens.font.semibold : Tokens.font.regular
        }
        QQC2.Label {
            Layout.fillWidth: true
            visible: card.note.length > 0
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
            text: card.note
            color: Tokens.color.textSecondary
            font.family: Tokens.font.textFamily
            font.pixelSize: Tokens.font.footnote
        }
    }
}
