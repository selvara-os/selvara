/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Templates as T
import org.@DISTRO_ID@.design

// A hairline between the groups of a GreeterMenu.
T.MenuSeparator {
    implicitHeight: 9
    topPadding: 4
    bottomPadding: 4
    leftPadding: 10
    rightPadding: 10
    contentItem: Rectangle {
        implicitHeight: 1
        color: ImageTokens.stroke
    }
}
