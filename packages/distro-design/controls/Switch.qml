/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Templates as T

import org.@DISTRO_ID@.design

// A switch: a pill that is the accent when on, with a round knob that
// moves on the micro spring.
T.Switch {
    id: control

    implicitWidth: Math.max(implicitBackgroundWidth + leftInset + rightInset, implicitContentWidth + leftPadding + rightPadding)
    implicitHeight: Math.max(implicitBackgroundHeight + topInset + bottomInset, implicitContentHeight + topPadding + bottomPadding, implicitIndicatorHeight + topPadding + bottomPadding)
    spacing: Tokens.spacing.s
    hoverEnabled: true

    indicator: Rectangle {
        implicitWidth: 40
        implicitHeight: 24
        x: control.text ? (control.mirrored ? control.width - width - control.rightPadding : control.leftPadding) : control.leftPadding + (control.availableWidth - width) / 2
        y: control.topPadding + (control.availableHeight - height) / 2
        radius: height / 2
        color: control.checked ? Tokens.color.accent : (control.hovered ? Tokens.color.controlPressed : Tokens.color.controlHover)
        opacity: control.enabled ? 1 : 0.4
        Behavior on color {
            ColorAnimation { duration: Tokens.motion.fast }
        }

        Rectangle {
            id: knob
            property real place: control.checked ? 1 : 0
            Spring on place {
                preset: Motion.micro
            }
            width: 20 + (control.down ? 4 : 0)
            height: 20
            radius: 10
            x: 2 + place * (parent.width - 4 - width)
            y: 2
            color: "#FFFFFF"
            Behavior on width {
                NumberAnimation { duration: Tokens.motion.fast }
            }
        }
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

    contentItem: Text {
        leftPadding: control.indicator && !control.mirrored ? control.indicator.width + control.spacing : 0
        rightPadding: control.indicator && control.mirrored ? control.indicator.width + control.spacing : 0
        text: control.text
        color: Tokens.color.text
        opacity: control.enabled ? 1 : 0.4
        font.family: Tokens.font.textFamily
        font.pixelSize: Tokens.font.body
        verticalAlignment: Text.AlignVCenter
        visible: control.text.length > 0
    }
}
