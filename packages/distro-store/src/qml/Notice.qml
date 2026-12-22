// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Layouts

import org.kde.kirigami as Kirigami

import org.@DISTRO_ID@.design

// A line of information about the whole Store, such as a source that
// could not be reached: a quiet card, never an alarm.
Rectangle {
    id: notice

    property string text: ""
    // What the source said, behind "Show details".
    property string details: ""
    property bool warning: false

    Layout.fillWidth: true
    implicitHeight: content.implicitHeight + Tokens.spacing.m * 2
    radius: Tokens.radius.panel
    color: Tokens.color.surface1
    Accessible.role: Accessible.StaticText
    Accessible.name: text

    ColumnLayout {
        id: content
        anchors.fill: parent
        anchors.margins: Tokens.spacing.m
        spacing: Tokens.spacing.xs

        RowLayout {
            id: row
            Layout.fillWidth: true
            spacing: Tokens.spacing.m
            Kirigami.Icon {
                Layout.alignment: Qt.AlignTop
                Layout.preferredWidth: Tokens.size.icon
                Layout.preferredHeight: Tokens.size.icon
                source: notice.warning ? "dialog-warning-symbolic" : "dialog-information-symbolic"
                isMask: true
                color: Tokens.color.textSecondary
            }
            Text {
                Layout.fillWidth: true
                text: notice.text
                textFormat: Text.PlainText
                wrapMode: Text.WordWrap
                color: Tokens.color.text
                font.family: Tokens.font.textFamily
                font.pixelSize: Tokens.font.body
            }
        }
        ErrorDetails {
            Layout.fillWidth: true
            details: notice.details
        }
    }
}
