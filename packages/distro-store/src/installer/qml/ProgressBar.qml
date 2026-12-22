// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick

import org.@DISTRO_ID@.design

// The progress of the work: a pill track with the accent filling it from
// the left, the fill moving on a critically damped spring so that a jump of
// the figure is a glide, never a jolt. value from 0 to 100, below 0 while
// the amount is not known: a short segment then travels along the track.
Item {
    id: bar

    property int value: -1
    readonly property bool known: value >= 0

    implicitWidth: 240
    implicitHeight: 6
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
            property real shown: bar.known ? bar.value / 100 : 0
            Spring on shown {
                preset: Motion.page
            }
            // The travelling segment.
            property real place: 0
            width: bar.known ? Math.max(height, track.width * Math.max(0, Math.min(1, shown))) : track.width * 0.3
            x: bar.known ? 0 : (track.width - width) * place
            SequentialAnimation on place {
                running: !bar.known && bar.visible && Tokens.motion.enabled
                loops: Animation.Infinite
                NumberAnimation {
                    to: 1
                    duration: Tokens.motion.emphasized * 2
                    easing.type: Easing.InOutCubic
                }
                NumberAnimation {
                    to: 0
                    duration: Tokens.motion.emphasized * 2
                    easing.type: Easing.InOutCubic
                }
            }
        }
    }
}
