/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Templates as T

import org.@DISTRO_ID@.design

T.RadioButton {
    id: control

    implicitWidth: Math.max(implicitBackgroundWidth + leftInset + rightInset, implicitContentWidth + leftPadding + rightPadding)
    implicitHeight: Math.max(implicitBackgroundHeight + topInset + bottomInset, implicitContentHeight + topPadding + bottomPadding, implicitIndicatorHeight + topPadding + bottomPadding)
    spacing: Tokens.spacing.s
    hoverEnabled: true

    Give {
        id: give
        pressed: control.down
        press: Motion.iconPressGive
    }

    indicator: Rectangle {
        id: indicatorBox
        // The mark pops in and out.
        property real mark: control.checked ? 1 : 0
        Spring on mark {
            preset: Motion.micro
        }
        scale: give.value
        Behavior on color {
            enabled: Tokens.motion.enabled
            ColorAnimation { duration: Tokens.motion.fast }
        }
        implicitWidth: 18
        implicitHeight: 18
        x: control.text ? (control.mirrored ? control.width - width - control.rightPadding : control.leftPadding) : control.leftPadding + (control.availableWidth - width) / 2
        y: control.topPadding + (control.availableHeight - height) / 2
        radius: 9
        opacity: control.enabled ? 1 : 0.4
        color: control.checked ? Tokens.color.accent : (control.hovered ? Tokens.color.controlPressed : Tokens.color.controlHover)
        Rectangle {
            anchors.centerIn: parent
            width: 8
            height: 8
            radius: 4
            visible: indicatorBox.mark > 0.01
            opacity: Math.min(1, indicatorBox.mark)
            scale: indicatorBox.mark
            color: Tokens.color.textOnAccent
        }
        Rectangle {
            anchors.fill: parent
            anchors.margins: -3
            radius: width / 2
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
    }
}
