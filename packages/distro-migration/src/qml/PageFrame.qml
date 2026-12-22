// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts

import org.@DISTRO_ID@.design

// One step of the assistant: a title, a line under it, the content that
// scrolls, and the buttons at the bottom.
Item {
    id: frame

    property string title
    property string subtitle
    default property alias content: column.data
    property alias buttons: buttonRow.data

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: Tokens.spacing.xl
        spacing: Tokens.spacing.l

        ColumnLayout {
            Layout.alignment: Qt.AlignHCenter
            Layout.fillWidth: true
            Layout.maximumWidth: Tokens.size.settingsPageWidth
            spacing: Tokens.spacing.xs
            Text {
                Layout.fillWidth: true
                text: frame.title
                wrapMode: Text.WordWrap
                color: Tokens.color.text
                font.family: Tokens.font.displayFamily
                font.pixelSize: Tokens.font.title
                font.weight: Tokens.font.semibold
                Accessible.role: Accessible.Heading
                Accessible.name: text
            }
            Text {
                Layout.fillWidth: true
                visible: text.length > 0
                text: frame.subtitle
                wrapMode: Text.WordWrap
                color: Tokens.color.textSecondary
                font.family: Tokens.font.textFamily
                font.pixelSize: Tokens.font.body
            }
        }

        QQC2.ScrollView {
            id: scroll
            Layout.fillWidth: true
            Layout.fillHeight: true
            contentWidth: availableWidth
            clip: true
            ColumnLayout {
                id: column
                x: Math.max(0, (scroll.availableWidth - width) / 2)
                width: Math.min(Tokens.size.settingsPageWidth, scroll.availableWidth)
                spacing: Tokens.spacing.xl
            }
        }

        RowLayout {
            id: buttonRow
            Layout.alignment: Qt.AlignHCenter
            Layout.fillWidth: true
            Layout.maximumWidth: Tokens.size.settingsPageWidth
            spacing: Tokens.spacing.s
        }
    }
}
