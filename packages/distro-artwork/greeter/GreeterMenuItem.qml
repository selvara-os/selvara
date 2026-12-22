/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Templates as T
import org.@DISTRO_ID@.design

// An entry of GreeterMenu: a check mark when chosen, the name in Geist,
// a rounded highlight under the pointer or the keyboard focus.
T.MenuItem {
    id: item

    implicitWidth: leftPadding + contentItem.implicitWidth + rightPadding
    implicitHeight: 34
    leftPadding: 32
    rightPadding: 16
    hoverEnabled: true

    Accessible.name: text
    Accessible.checkable: checkable
    Accessible.checked: checked

    indicator: Text {
        x: 10
        anchors.verticalCenter: parent.verticalCenter
        visible: item.checked
        text: "✓"
        color: ImageTokens.text
        font.family: ImageTokens.font.family
        font.pixelSize: ImageTokens.font.caption
        font.weight: ImageTokens.font.semibold
    }

    contentItem: Text {
        text: item.text
        color: item.enabled ? ImageTokens.text : ImageTokens.textTertiary
        font.family: ImageTokens.font.family
        font.pixelSize: ImageTokens.font.caption
        font.weight: ImageTokens.font.medium
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideNone
    }

    background: Rectangle {
        radius: 8
        color: item.down ? ImageTokens.fillPressed : item.highlighted || item.hovered ? ImageTokens.fill : "transparent"
    }
}
