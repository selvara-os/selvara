/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Templates as T

import org.@DISTRO_ID@.design

// A scroll bar: a thin rounded bar that shows while the content moves or
// the pointer is on it, and fades away.
T.ScrollBar {
    id: control

    implicitWidth: Math.max(implicitBackgroundWidth + leftInset + rightInset, implicitContentWidth + leftPadding + rightPadding)
    implicitHeight: Math.max(implicitBackgroundHeight + topInset + bottomInset, implicitContentHeight + topPadding + bottomPadding)
    padding: 3
    visible: control.policy !== T.ScrollBar.AlwaysOff
    minimumSize: orientation === Qt.Horizontal ? height / width : width / height
    hoverEnabled: true

    contentItem: Rectangle {
        implicitWidth: control.interactive && (control.hovered || control.pressed) ? 8 : 5
        implicitHeight: control.interactive && (control.hovered || control.pressed) ? 8 : 5
        radius: Math.min(width, height) / 2
        color: Tokens.color.text
        opacity: control.size < 1.0 && (control.policy === T.ScrollBar.AlwaysOn || control.active) ? (control.pressed ? 0.55 : 0.35) : 0
        Behavior on opacity {
            NumberAnimation { duration: Tokens.motion.normal }
        }
    }
}
