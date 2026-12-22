/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick

import org.@DISTRO_ID@.design

// The small sound-wave mark on the dock icon of an application that is
// playing sound (Whisper, ADR-0475): a dark pill with a few bars of
// different heights, crossed out when the application is muted. It is
// drawn over the icon's picture, so its colours do not follow the theme
// (the same as a badge's). While sound plays its bars move like the level
// bars of the compact island (item 17); they settle to rest when the sound is
// paused or muted, and the mark goes when no stream is left. The bars do
// not move at the Minimal animation level.
Item {
    id: mark

    // The icon's width: the mark is sized and placed from it, at the
    // icon's top left corner.
    property real iconWidth: 0
    property bool muted: false
    // Sound is coming out now; false while the player is paused, when the
    // bars keep the shape they had.
    property bool playing: true
    // Appears with the micro spring; at the Minimal level at once.
    property bool shown: true

    // The wave's phase runs only while the mark shows and sound comes out.
    // It is started and stopped, never paused: a pause set while the
    // animation was not running could leave the bars frozen while the music
    // played.
    readonly property bool moving: shown && playing && !muted && Tokens.motion.enabled
    property real phase: 0
    NumberAnimation {
        target: mark
        property: "phase"
        from: 0
        to: Math.PI * 2
        duration: 1600
        loops: Animation.Infinite
        running: mark.moving || mark.energy > 0.001
    }
    // How lively the wave is: it rises when sound starts and settles to the
    // resting shape when it stops, instead of freezing wherever it was.
    property real energy: moving ? 1 : 0
    Behavior on energy {
        enabled: Tokens.motion.enabled
        NumberAnimation {
            duration: 260
            easing.type: Easing.OutCubic
        }
    }

    property real appear: shown ? 1 : 0
    Spring on appear {
        preset: Motion.micro
    }
    opacity: Math.min(1, appear)
    scale: 0.6 + 0.4 * appear
    visible: appear > 0.01

    x: -Math.round(iconWidth * 0.06)
    y: -Math.round(iconWidth * 0.06)
    width: Math.round(iconWidth * 0.42)
    height: Math.round(iconWidth * 0.26)

    Accessible.ignored: true

    Rectangle {
        anchors.fill: parent
        radius: Tokens.radius.pill
        color: ImageTokens.scrimStrong
        border.width: 1
        border.color: ImageTokens.stroke
    }
    Row {
        id: bars
        anchors.centerIn: parent
        spacing: Math.max(1, Math.round(mark.height * 0.09))
        opacity: mark.muted ? 0.5 : 1
        Repeater {
            // Resting height as a share of the pill, and how many times the
            // bar swings in one turn of the phase (whole numbers: the loop
            // has no seam).
            model: [
                { rest: 0.26, turns: 2, offset: 0.0 },
                { rest: 0.48, turns: 3, offset: 1.9 },
                { rest: 0.34, turns: 2, offset: 3.4 },
                { rest: 0.56, turns: 3, offset: 4.6 },
                { rest: 0.28, turns: 2, offset: 1.1 }
            ]
            delegate: Item {
                id: slot
                required property var modelData
                width: Math.max(1.5, mark.height * 0.09)
                height: mark.height * 0.68
                // The share of the slot the bar fills now. Scaled rather
                // than resized: whole pixels made the bars jump up and down.
                readonly property real wave: 0.5 + 0.5 * Math.sin(mark.phase * modelData.turns + modelData.offset)
                readonly property real level: (modelData.rest + mark.energy * (0.24 + 0.76 * wave - modelData.rest)) / 1.0
                Rectangle {
                    width: parent.width
                    height: parent.height
                    radius: width / 2
                    color: ImageTokens.text
                    antialiasing: true
                    transform: Scale {
                        origin.y: slot.height / 2
                        yScale: Math.max(slot.width / Math.max(1, slot.height), Math.min(1, slot.level))
                    }
                }
            }
        }
    }
    // The stroke across the bars: the sound is off.
    Rectangle {
        visible: mark.muted
        anchors.centerIn: parent
        width: Math.max(1.5, mark.height * 0.09)
        height: mark.height * 0.78
        radius: width / 2
        rotation: 45
        color: ImageTokens.text
    }
}
