// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Controls as QQC2

import org.@DISTRO_ID@.design

// The main button of a dialog whose action cannot be taken back without
// another step (delete, go back): the destructive colour instead of the
// accent.
QQC2.Button {
    id: control

    contentItem: Text {
        text: control.text
        textFormat: Text.PlainText
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        color: control.enabled ? Tokens.color.textOnDestructive : Tokens.color.textTertiary
        font.family: Tokens.font.family
        font.pixelSize: Tokens.font.label
        font.weight: Tokens.font.medium
    }
    background: Rectangle {
        implicitWidth: 64
        implicitHeight: 30
        radius: height / 2
        color: !control.enabled ? Tokens.color.control
            : control.down ? Qt.darker(Tokens.color.destructive, 1.12)
            : control.hovered ? Qt.lighter(Tokens.color.destructive, 1.06) : Tokens.color.destructive
        Rectangle {
            anchors.fill: parent
            anchors.margins: -3
            radius: height / 2
            color: "transparent"
            border.width: 2
            border.color: Tokens.color.focusRing
            visible: control.visualFocus
        }
    }
}
