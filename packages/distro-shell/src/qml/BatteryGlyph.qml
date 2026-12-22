/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick

import org.kde.kirigami as Kirigami

import org.@DISTRO_ID@.design

// The battery as the top bar and the control center draw it: an outline
// filled to the charge, with a bolt beside it while the machine is on
// mains power (charging, full or held at a charge limit). The bolt comes
// and goes with the cable: a fade and a small give at the Full animation
// level, a short fade at Reduced, at once at Minimal. The state comes from
// BatteryStatus (Solid and PowerDevil), never from the file system.
Item {
    id: glyph

    property int percent: 0
    property bool charging: false
    property bool pluggedIn: false
    property color color: Tokens.color.text
    // The height of the body; everything else follows from it.
    property real bodyHeight: Tokens.size.topBarIcon * 0.6

    readonly property real bodyWidth: bodyHeight * 1.9
    readonly property real boltWidth: bodyHeight * 0.7

    // 0 on battery, 1 on mains power.
    property real bolt: pluggedIn ? 1 : 0
    Behavior on bolt {
        enabled: Appearance.animationLevel !== Appearance.Minimal
        NumberAnimation {
            duration: Appearance.animationLevel === Appearance.Full ? Tokens.motion.normal : 120
            easing.type: Tokens.motion.easing
        }
    }

    readonly property color fillColor: pluggedIn ? Tokens.color.success
        : percent <= 10 ? Tokens.color.destructive : color

    implicitHeight: Tokens.size.topBarIcon
    // The bolt takes its room only while it shows, so the bar does not
    // keep a gap on battery.
    implicitWidth: bodyWidth + 2 + (boltWidth + 1) * bolt

    Kirigami.Icon {
        id: boltIcon
        anchors.verticalCenter: parent.verticalCenter
        x: 0
        width: glyph.boltWidth + 2
        height: width
        source: "@DISTRO_ID@-battery-bolt-symbolic"
        isMask: true
        color: glyph.fillColor
        opacity: glyph.bolt
        scale: Appearance.animationLevel === Appearance.Full ? 0.7 + 0.3 * glyph.bolt : 1
        visible: glyph.bolt > 0.01
    }

    Item {
        id: battery
        anchors.verticalCenter: parent.verticalCenter
        x: (glyph.boltWidth + 1) * glyph.bolt
        width: glyph.bodyWidth + 2
        height: glyph.bodyHeight

        Rectangle {
            id: body
            width: glyph.bodyWidth
            height: parent.height
            radius: height * 0.3
            color: "transparent"
            border.width: 1.3
            border.color: Qt.alpha(glyph.color, 0.75)

            Rectangle {
                x: 2.3
                y: 2.3
                height: parent.height - 4.6
                width: Math.max(2, (parent.width - 4.6) * Math.max(0, Math.min(100, glyph.percent)) / 100)
                radius: Math.max(1, height * 0.2)
                color: glyph.fillColor
                Behavior on color {
                    enabled: Appearance.animationLevel !== Appearance.Minimal
                    ColorAnimation { duration: Tokens.motion.fast }
                }
            }
        }
        Rectangle {
            anchors.left: body.right
            anchors.leftMargin: 0.5
            anchors.verticalCenter: parent.verticalCenter
            width: 1.5
            height: glyph.bodyHeight * 0.38
            radius: 0.75
            color: Qt.alpha(glyph.color, 0.75)
        }
    }
}
