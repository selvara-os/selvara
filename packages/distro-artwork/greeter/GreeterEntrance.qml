/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import org.@DISTRO_ID@.design

// The opening of the login and lock screens (ADR-0217, docs/beta1-spec.md
// 7.3): the picture comes up from black, the clock settles into its place
// and a moment later the user, the field and the buttons rise to theirs,
// each on the glide spring, going from blurred to sharp. With Reduced motion they only fade in; with
// Minimal they are simply there. Without graphics acceleration there is no
// blur: the software renderer draws no effects.
Item {
    id: entrance

    property real progress: 0
    Spring on progress {
        id: progressSpring
        preset: Motion.glide
        reduced: Spring.Fade
    }
    readonly property bool slides: Appearance.animationLevel === Appearance.Full
    // The opacity of what comes in.
    readonly property real visibility: slides ? 1 : Math.min(1, progress)
    // How out of focus what comes in still is, 0 to 1; each item applies
    // it as a blur layer.
    readonly property real blur: slides && GraphicsInfo.api !== GraphicsInfo.Software ? Math.max(0, Math.min(1, 1 - progress)) : 0

    // How far from its place an item is now, for a start `distance` away.
    function offset(distance) {
        return slides ? (1 - progress) * distance : 0;
    }

    // What comes a moment after the clock: the user, the field, the buttons.
    property real follow: 0
    Spring on follow {
        id: followSpring
        preset: Motion.glide
        reduced: Spring.Fade
    }
    readonly property real followVisibility: slides ? Math.max(0, Math.min(1, follow)) : Math.min(1, follow)
    function followOffset(distance) {
        return slides ? (1 - follow) * distance : 0;
    }

    // From black (0) to the picture (1). It reaches 1 by itself even if the
    // screen is never told to start, so the field can never stay covered.
    property real wake: 0
    Behavior on wake {
        enabled: Appearance.animationLevel !== Appearance.Minimal
        NumberAnimation { duration: 520; easing.type: Easing.OutCubic }
    }
    property Timer lateStart: Timer {
        interval: 800
        running: true
        onTriggered: entrance.start()
    }
    property Timer followDelay: Timer {
        interval: 140
        onTriggered: entrance.follow = 1
    }

    property bool started: false
    function start() {
        if (started)
            return;
        started = true;
        wake = 1;
        if (Appearance.animationLevel === Appearance.Minimal) {
            progressSpring.jump(1);
            followSpring.jump(1);
        } else {
            progress = 1;
            followDelay.start();
        }
    }
}
