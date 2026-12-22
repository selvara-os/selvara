/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Templates as T

import org.@DISTRO_ID@.design

T.ToolTip {
    id: control

    x: parent ? (parent.width - implicitWidth) / 2 : 0
    y: -implicitHeight - Tokens.spacing.xs
    implicitWidth: Math.max(implicitBackgroundWidth + leftInset + rightInset, contentWidth + leftPadding + rightPadding)
    implicitHeight: Math.max(implicitBackgroundHeight + topInset + bottomInset, contentHeight + topPadding + bottomPadding)
    margins: Tokens.spacing.s
    leftPadding: Tokens.spacing.m
    rightPadding: Tokens.spacing.m
    topPadding: Tokens.spacing.xs
    bottomPadding: Tokens.spacing.xs
    closePolicy: T.Popup.CloseOnEscape | T.Popup.CloseOnPressOutsideParent | T.Popup.CloseOnReleaseOutsideParent

    // Rises into place and goes out quickly.
    enter: Transition {
        ParallelAnimation {
            NumberAnimation { property: "opacity"; from: 0; to: 1; duration: Tokens.motion.fast }
            NumberAnimation { property: "scale"; from: 0.94; to: 1; duration: Tokens.motion.normal; easing.type: Tokens.motion.easing }
        }
    }
    exit: Transition {
        NumberAnimation { property: "opacity"; to: 0; duration: Tokens.motion.fast }
    }
    transformOrigin: T.Popup.Bottom

    contentItem: Text {
        text: control.text
        textFormat: Text.PlainText
        wrapMode: Text.Wrap
        color: Tokens.color.text
        font.family: Tokens.font.family
        font.pixelSize: Tokens.font.caption
        font.weight: Tokens.font.medium
    }

    background: Rectangle {
        radius: Math.min(height / 2, Tokens.radius.menu)
        color: Tokens.color.surface2
        border.width: 1
        border.color: Tokens.color.border
    }
}
