/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Controls
import org.@DISTRO_ID@.design

// A round icon button for the corners of the login and lock screens. The
// text is the accessible name and, unless a label shows it already, the
// tooltip (our own, GreeterToolTip). The icons are drawn here
// ("settings", "power") as plain light images: the login screen runs
// before any session and cannot count on an icon theme or on the style
// tinting icons.
RoundButton {
    id: button

    property string iconName
    // Off where a visible label under the button says the same.
    property bool showToolTip: true

    width: 44
    height: 44
    contentItem: Item {
        Image {
            anchors.centerIn: parent
            width: 20
            height: 20
            sourceSize: Qt.size(40, 40)
            source: button.iconName ? Qt.resolvedUrl("icons/" + button.iconName + ".svg") : ""
        }
    }
    Accessible.name: text
    GreeterToolTip {
        visible: button.showToolTip && (button.hovered || button.visualFocus) && button.text.length > 0
        text: button.text
    }
    background: Rectangle {
        radius: width / 2
        color: button.down || button.checked ? ImageTokens.fillPressed : button.hovered ? ImageTokens.fillHover : ImageTokens.fill
        border.width: button.visualFocus ? 2 : 0
        border.color: ImageTokens.strokeStrong
    }
}
