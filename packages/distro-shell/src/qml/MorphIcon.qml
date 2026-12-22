/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick

import org.kde.kirigami as Kirigami

import org.@DISTRO_ID@.design

// A symbol that turns into the next one: play into pause, a microphone into
// a muted one. The old one shrinks and turns away while the new one comes
// (a plain cross-fade with motion reduced).
Item {
    id: morph

    property string source
    property color color: Tokens.color.text

    property string current: source
    property string previous: ""
    property real turned: 1
    property bool ready: false

    onSourceChanged: {
        if (!ready || source === current) {
            current = source;
            return;
        }
        previous = current;
        current = source;
        if (visible && Tokens.motion.enabled)
            change.restart();
        else
            turned = 1;
    }
    Component.onCompleted: {
        current = source;
        ready = true;
    }
    NumberAnimation {
        id: change
        target: morph
        property: "turned"
        from: 0
        to: 1
        duration: Tokens.motion.normal
        easing.type: Tokens.motion.easing
    }

    Kirigami.Icon {
        anchors.fill: parent
        visible: morph.turned < 1
        source: morph.previous
        isMask: true
        color: morph.color
        opacity: 1 - morph.turned
        scale: Motion.reduced ? 1 : 1 - morph.turned * 0.6
        rotation: Motion.reduced ? 0 : morph.turned * 60
    }
    Kirigami.Icon {
        anchors.fill: parent
        source: morph.current
        isMask: true
        color: morph.color
        opacity: morph.turned
        scale: Motion.reduced ? 1 : 0.4 + morph.turned * 0.6
        rotation: Motion.reduced ? 0 : (morph.turned - 1) * 60
    }
}
