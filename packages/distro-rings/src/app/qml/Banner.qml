// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Layouts

import org.kde.kirigami as Kirigami

import org.@DISTRO_ID@.design

// A line about the rings as a whole (going back at the next restart,
// started from a ring, space): a quiet card with its actions under the
// text. It grows into place when it appears.
Rectangle {
    id: banner

    property string text: ""
    property string icon: "dialog-information-symbolic"
    default property alias actions: actionRow.data

    Layout.fillWidth: true
    implicitHeight: visible ? content.implicitHeight + Tokens.spacing.m * 2 : 0
    radius: Tokens.radius.panel
    color: Tokens.color.surface1
    border.width: 1
    border.color: Tokens.color.border
    Accessible.role: Accessible.AlertMessage
    Accessible.name: text

    property real shown: visible ? 1 : 0
    Spring on shown {
        preset: Motion.snappy
    }
    opacity: shown
    scale: 0.98 + 0.02 * shown

    ColumnLayout {
        id: content
        anchors.fill: parent
        anchors.margins: Tokens.spacing.m
        spacing: Tokens.spacing.s

        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.m
            Kirigami.Icon {
                Layout.alignment: Qt.AlignTop
                Layout.preferredWidth: Tokens.size.icon
                Layout.preferredHeight: Tokens.size.icon
                source: banner.icon
                isMask: true
                color: Tokens.color.textSecondary
            }
            Text {
                Layout.fillWidth: true
                text: banner.text
                textFormat: Text.PlainText
                wrapMode: Text.WordWrap
                color: Tokens.color.text
                font.family: Tokens.font.textFamily
                font.pixelSize: Tokens.font.body
            }
        }
        Flow {
            id: actionRow
            Layout.fillWidth: true
            Layout.leftMargin: Tokens.size.icon + Tokens.spacing.m
            spacing: Tokens.spacing.s
            visible: children.length > 0
        }
    }
}
