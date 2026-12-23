/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Controls as QQC2

import org.kde.kirigami as Kirigami

import org.@DISTRO_ID@.design

// A pill button of the shell's panels and widgets: a symbol, a label or
// both. The main one is filled with the accent; what is chosen is tinted
// with it. It gives way under a press.
QQC2.AbstractButton {
    id: button

    property bool primary: false
    property bool chosen: false
    property string iconName: ""
    // What a symbol alone is called.
    property string label: text
    property int textSize: Tokens.font.caption
    // The words and the symbol; another colour on a filled card.
    property color ink: primary ? Tokens.color.textOnAccent : Tokens.color.text

    implicitHeight: Tokens.spacing.xxl
    implicitWidth: row.implicitWidth + Tokens.spacing.m * 2
    focusPolicy: Qt.StrongFocus
    opacity: enabled ? 1 : 0.4

    Accessible.role: Accessible.Button
    Accessible.name: label
    Keys.onReturnPressed: clicked()
    Keys.onEnterPressed: clicked()

    Give {
        id: give
        pressed: button.down
    }

    background: Rectangle {
        radius: Tokens.radius.control
        scale: give.value
        color: button.primary ? (button.down ? Qt.darker(Tokens.color.accent, 1.12) : button.hovered ? Qt.lighter(Tokens.color.accent, 1.08) : Tokens.color.accent)
            : button.chosen ? Tokens.color.selectionTint
            : button.down ? Tokens.color.controlPressed : button.hovered ? Tokens.color.controlHover : Tokens.color.control
        border.width: button.chosen ? 1 : 0
        border.color: Tokens.color.accent

        Rectangle {
            anchors.fill: parent
            anchors.margins: -3
            radius: Tokens.radius.control + 3
            color: "transparent"
            border.width: 2
            border.color: Tokens.color.focusRing
            visible: button.visualFocus
        }
    }
    contentItem: Item {
        implicitWidth: row.implicitWidth
        scale: give.value
        Row {
            id: row
            anchors.centerIn: parent
            spacing: Tokens.spacing.xs
            Kirigami.Icon {
                anchors.verticalCenter: parent.verticalCenter
                visible: button.iconName.length > 0
                width: Tokens.size.iconSmall
                height: width
                source: button.iconName
                isMask: true
                color: caption.color
            }
            Text {
                id: caption
                anchors.verticalCenter: parent.verticalCenter
                visible: text.length > 0
                width: Math.min(implicitWidth, Math.max(0, button.width - Tokens.spacing.s - (button.iconName.length > 0 ? Tokens.size.iconSmall + Tokens.spacing.xs : 0)))
                text: button.text
                textFormat: Text.PlainText
                elide: Text.ElideRight
                color: button.ink
                font.family: Tokens.font.family
                font.pixelSize: button.textSize
                font.weight: Tokens.font.medium
            }
        }
    }
}
