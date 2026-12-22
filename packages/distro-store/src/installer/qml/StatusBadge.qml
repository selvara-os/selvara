// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick

import org.@DISTRO_ID@.design

// The sign on the corner of the app's picture once the work is over: a green
// disc that pops in with a tick drawn from left to right, or a red one with
// an exclamation mark. Nothing for any other state.
Item {
    id: badge

    // "none", "done" or "failed".
    property string kind: "none"
    readonly property bool done: kind === "done"

    width: 28
    height: 28

    property real presence: kind === "none" ? 0 : 1
    Spring on presence {
        preset: Motion.island
        reduced: Spring.Fade
    }
    scale: Math.max(0, presence)
    opacity: Math.min(1, presence * 1.6)
    visible: presence > 0.01

    // How much of the tick is drawn.
    property real drawn: done ? 1 : 0
    Spring on drawn {
        preset: Motion.glide
        reduced: Spring.Jump
    }

    Rectangle {
        anchors.fill: parent
        radius: width / 2
        color: badge.done ? Tokens.color.success : Tokens.color.destructive
        border.width: 2
        border.color: Tokens.color.background
    }

    // The tick: two rounded strokes, shown through a window that opens to the right.
    Item {
        anchors.left: parent.left
        height: parent.height
        width: badge.width * Math.max(0, Math.min(1, badge.drawn))
        clip: true
        visible: badge.done || badge.drawn > 0.01
        Rectangle {
            x: 7.5
            y: 14.7 - 1.3
            width: 6.2
            height: 2.6
            radius: 1.3
            rotation: 45
            transformOrigin: Item.Left
            color: Tokens.color.textOnBadge
        }
        Rectangle {
            x: 11.9
            y: 19.1 - 1.3
            width: 12.4
            height: 2.6
            radius: 1.3
            rotation: -45
            transformOrigin: Item.Left
            color: Tokens.color.textOnBadge
        }
    }

    // The exclamation mark.
    Item {
        anchors.fill: parent
        visible: badge.kind === "failed"
        Rectangle {
            x: 12.7
            y: 6.5
            width: 2.6
            height: 10
            radius: 1.3
            color: Tokens.color.textOnDestructive
        }
        Rectangle {
            x: 12.6
            y: 18.6
            width: 2.8
            height: 2.8
            radius: 1.4
            color: Tokens.color.textOnDestructive
        }
    }
}
