// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Templates as T
import org.kde.kirigami as Kirigami
import org.@DISTRO_ID@.design

// One page in the navigation at the left.
T.AbstractButton {
    id: item

    property string symbol: ""
    property bool compact: false

    implicitHeight: Tokens.spacing.row
    hoverEnabled: true
    focusPolicy: Qt.StrongFocus
    Accessible.role: Accessible.PageTab
    Accessible.name: text
    Accessible.checkable: true
    Accessible.checked: checked

    background: Rectangle {
        radius: Tokens.radius.row
        color: item.checked ? Tokens.color.selectionTint : item.down ? Tokens.color.controlPressed : item.hovered ? Tokens.color.controlHover : "transparent"
        border.width: item.visualFocus ? 2 : 0
        border.color: Tokens.color.focusRing
    }
    contentItem: Item {
        Kirigami.Icon {
            id: icon
            x: item.compact ? (parent.width - width) / 2 : Tokens.spacing.m
            anchors.verticalCenter: parent.verticalCenter
            width: Tokens.size.iconSmall
            height: width
            source: item.symbol
            isMask: true
            color: Tokens.color.text
        }
        Text {
            visible: !item.compact
            anchors.left: icon.right
            anchors.right: parent.right
            anchors.margins: Tokens.spacing.m
            anchors.verticalCenter: parent.verticalCenter
            text: item.text
            textFormat: Text.PlainText
            elide: Text.ElideRight
            color: Tokens.color.text
            font.family: Tokens.font.family
            font.pixelSize: Tokens.font.label
            font.weight: Tokens.font.medium
        }
    }
}
