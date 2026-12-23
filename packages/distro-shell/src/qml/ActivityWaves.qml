/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick

import org.@DISTRO_ID@.design

// The waves of the music playing, in the colour given (the artwork's).
// They move only while running is set: playing, on screen and at the Full
// animation level; else they rest low. Only their scale animates.
Row {
    id: waves

    property color color: Tokens.color.accent
    property bool running: false
    // How much of their size the waves are drawn at.
    property real unit: 1
    property real barWidth: Math.max(1.5, 2 * unit)
    property var heights: [7, 13, 9, 12, 6]

    spacing: barWidth

    Repeater {
        model: waves.heights
        delegate: Rectangle {
            id: wave
            required property int modelData
            required property int index
            anchors.verticalCenter: parent.verticalCenter
            width: waves.barWidth
            height: Math.max(3, Math.round(modelData * waves.unit))
            radius: width / 2
            color: waves.color
            Behavior on color {
                enabled: Tokens.motion.enabled
                ColorAnimation {
                    duration: Tokens.motion.slow
                }
            }
            property real level: waves.running ? 1 : 0.35
            Behavior on level {
                enabled: Tokens.motion.enabled && !swing.running
                NumberAnimation {
                    duration: Tokens.motion.normal
                }
            }
            transform: Scale {
                origin.y: wave.height / 2
                yScale: wave.level
            }
            SequentialAnimation {
                id: swing
                running: waves.running
                loops: Animation.Infinite
                NumberAnimation { target: wave; property: "level"; to: 0.3 + (wave.index % 3) * 0.12; duration: 300 + (wave.index % 4) * 70; easing.type: Easing.InOutSine }
                NumberAnimation { target: wave; property: "level"; to: 1; duration: 330 + ((wave.index + 2) % 4) * 60; easing.type: Easing.InOutSine }
                onRunningChanged: if (!running) wave.level = Qt.binding(() => waves.running ? 1 : 0.35)
            }
        }
    }
}
