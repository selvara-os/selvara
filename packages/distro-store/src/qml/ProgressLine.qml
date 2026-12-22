// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick

import org.@DISTRO_ID@.design

// A thin progress bar in the accent colour (docs/beta1-spec.md 6.3). value
// from 0 to 100; below 0 while the amount is not known, when a short
// segment travels along the track on a spring.
Item {
    id: line

    property int value: -1
    readonly property bool known: value >= 0

    implicitWidth: 120
    implicitHeight: 4
    Accessible.role: Accessible.ProgressBar
    Accessible.name: known ? i18nc("@info accessible progress, %1 percent", "%1%", value) : i18nc("@info accessible progress of unknown length", "Working")

    Rectangle {
        id: track
        anchors.fill: parent
        radius: height / 2
        color: Tokens.color.control
        clip: true

        Rectangle {
            id: fill
            height: parent.height
            radius: height / 2
            color: Tokens.color.accent
            property real shown: line.known ? line.value / 100 : 0
            Spring on shown {
                preset: Motion.snappy
            }
            // The travelling segment: from one end to the other.
            property real place: 0
            Spring on place {
                preset: Motion.glide
            }
            width: line.known ? Math.max(height, track.width * shown) : track.width * 0.3
            x: line.known ? 0 : (track.width - width) * place
        }
    }

    Timer {
        interval: 700
        repeat: true
        running: !line.known && line.visible
        triggeredOnStart: true
        onTriggered: fill.place = fill.place < 0.5 ? 1 : 0
    }
}
