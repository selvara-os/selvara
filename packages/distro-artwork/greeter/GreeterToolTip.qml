/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Templates as T
import org.@DISTRO_ID@.design

// The tooltip of the login and lock screens: a small dark pill in Geist
// above its button, never the default Qt tooltip.
T.ToolTip {
    id: tip

    x: parent ? Math.round((parent.width - width) / 2) : 0
    y: -height - 10
    implicitWidth: contentItem.implicitWidth + leftPadding + rightPadding
    implicitHeight: contentItem.implicitHeight + topPadding + bottomPadding
    leftPadding: 12
    rightPadding: 12
    topPadding: 7
    bottomPadding: 7
    margins: 8
    delay: 400
    closePolicy: T.Popup.CloseOnEscape | T.Popup.CloseOnPressOutsideParent | T.Popup.CloseOnReleaseOutsideParent

    contentItem: Text {
        text: tip.text
        color: ImageTokens.text
        font.family: ImageTokens.font.family
        font.pixelSize: ImageTokens.font.caption
        font.weight: ImageTokens.font.medium
    }
    background: Rectangle {
        radius: height / 2
        color: ImageTokens.menu
        border.width: 1
        border.color: ImageTokens.islandRim
    }
    enter: Transition {
        NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 120; easing.type: Easing.OutCubic }
    }
    exit: Transition {
        NumberAnimation { property: "opacity"; to: 0; duration: 80 }
    }
}
