/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Templates as T

import org.kde.kirigami as Kirigami

import org.@DISTRO_ID@.design

// A button: a pill. The main button of a dialog or a page (highlighted) is
// the accent with dark, solid text on it; every other one is a quiet fill.
// One that cannot be used is the quiet fill with the tertiary text, also
// the main one: faded accent under faded dark text was unreadable.
T.Button {
    id: control

    implicitWidth: Math.max(implicitBackgroundWidth + leftInset + rightInset, implicitContentWidth + leftPadding + rightPadding)
    implicitHeight: Math.max(implicitBackgroundHeight + topInset + bottomInset, implicitContentHeight + topPadding + bottomPadding)
    leftPadding: Tokens.spacing.l
    rightPadding: Tokens.spacing.l
    topPadding: Tokens.spacing.xs
    bottomPadding: Tokens.spacing.xs
    spacing: Tokens.spacing.xs
    hoverEnabled: true

    readonly property color foreground: !control.enabled ? Tokens.color.textTertiary
        : control.highlighted || control.checked ? Tokens.color.textOnAccent : Tokens.color.text
    property real press: control.down ? 0.97 : 1
    Spring on press {
        preset: Motion.micro
    }
    scale: press

    // Centred in whatever room the button has: a square button with only an
    // icon is narrower than its paddings, and a row that started at the left
    // one drew the icon off to the side.
    contentItem: Item {
        implicitWidth: content.implicitWidth
        implicitHeight: content.implicitHeight
        Row {
            id: content
            anchors.centerIn: parent
            spacing: control.spacing
            Kirigami.Icon {
                anchors.verticalCenter: parent.verticalCenter
                width: Tokens.size.iconSmall
                height: width
                visible: control.icon.name.length > 0 && control.display !== T.AbstractButton.TextOnly
                source: control.icon.name
                isMask: true
                color: control.foreground
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                visible: control.display !== T.AbstractButton.IconOnly && text.length > 0
                text: control.text
                textFormat: Text.PlainText
                color: control.foreground
                font.family: Tokens.font.family
                font.pixelSize: Tokens.font.label
                font.weight: Tokens.font.medium
            }
        }
    }

    background: Rectangle {
        Behavior on color {
            enabled: Tokens.motion.enabled
            ColorAnimation { duration: Tokens.motion.fast }
        }
        implicitWidth: 64
        implicitHeight: 30
        radius: Tokens.radius.control
        color: !control.enabled ? (control.flat ? "transparent" : Tokens.color.control)
            : control.highlighted || control.checked
            ? (control.down ? Qt.darker(Tokens.color.accent, 1.12) : control.hovered ? Qt.lighter(Tokens.color.accent, 1.06) : Tokens.color.accent)
            : control.flat && !control.hovered && !control.down ? "transparent"
            : control.down ? Tokens.color.controlPressed : control.hovered ? Tokens.color.controlHover : Tokens.color.control
        Rectangle {
            anchors.fill: parent
            anchors.margins: -3
            radius: Tokens.radius.control + 3
            color: "transparent"
            border.width: 2
            border.color: Tokens.color.focusRing
            visible: control.visualFocus
        }
    }
}
