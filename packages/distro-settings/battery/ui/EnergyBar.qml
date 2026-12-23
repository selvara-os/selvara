// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import org.@DISTRO_ID@.design

// How much of what the listed apps used one of them used: a thin bar in the
// accent colour that grows into place.
Item {
    id: bar

    // 0 to 1.
    property real share: 0
    property color fill: Tokens.color.accent

    implicitWidth: 120
    implicitHeight: 6

    Rectangle {
        anchors.fill: parent
        radius: height / 2
        color: Tokens.color.control
    }
    Rectangle {
        height: parent.height
        width: Math.max(parent.height, parent.width * bar.share)
        radius: height / 2
        color: bar.fill
        Behavior on width {
            enabled: Tokens.motion.enabled
            NumberAnimation {
                duration: Tokens.motion.normal
                easing.type: Tokens.motion.easing
            }
        }
    }
}
