/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick

// One piece of content arriving: it rises into its place and fades in,
// order steps after the first. It plays when trigger changes (the number
// of times a panel has opened) or when play() is called, never when it is
// created: delegates rebuilt by a model show as they are. At rest nothing
// runs. With motion reduced nothing moves.
//
//     Entrance { id: entrance; trigger: panel.openings; order: 1 }
//     opacity: entrance.opacity
//     transform: Translate { y: entrance.offset }
QtObject {
    id: entrance

    property int trigger: 0
    property int order: 0
    property real shift: Motion.arriveShift
    property real shown: 1
    readonly property real opacity: Math.max(0, Math.min(1, shown * 1.4))
    readonly property real offset: (1 - shown) * shift

    property bool ready: false
    Component.onCompleted: ready = true
    onTriggerChanged: if (ready && trigger > 0) play()

    function play() {
        animation.stop();
        if (!Tokens.motion.enabled || Motion.reduced) {
            shown = 1;
            return;
        }
        shown = 0;
        animation.start();
    }

    property SequentialAnimation animation: SequentialAnimation {
        PauseAnimation {
            duration: Math.max(0, Math.min(entrance.order, Motion.arriveSteps)) * Motion.arriveStagger
        }
        NumberAnimation {
            target: entrance
            property: "shown"
            to: 1
            duration: Motion.arriveDuration
            easing.type: Tokens.motion.easingEmphasized
            easing.overshoot: Motion.arriveOvershoot
        }
    }
}
