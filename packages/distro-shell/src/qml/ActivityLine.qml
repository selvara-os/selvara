/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick

import org.@DISTRO_ID@.design

// One line of words that, when it changes, leaves upwards while the next
// one comes from below (a plain cross-fade with motion reduced). The width
// is given by what holds it.
Item {
    id: line

    property string text
    property color color: Tokens.color.text
    property alias font: now.font
    property int elide: Text.ElideRight
    // Off where nothing may move.
    property bool animate: true

    property string current
    property string previous
    property real turned: 1
    property bool ready: false

    // Measured apart from the lines drawn: what takes its width from this
    // and gives it back to them is no loop.
    implicitWidth: Math.ceil(measure.advanceWidth) + 1
    implicitHeight: Math.ceil(metrics.height)
    clip: turned < 1

    Accessible.role: Accessible.StaticText
    Accessible.name: text

    onTextChanged: {
        if (!ready || text === current)
            return;
        previous = current;
        current = text;
        if (animate && visible && Tokens.motion.enabled)
            change.restart();
        else
            turned = 1;
    }
    Component.onCompleted: {
        current = text;
        ready = true;
    }
    NumberAnimation {
        id: change
        target: line
        property: "turned"
        from: 0
        to: 1
        duration: Tokens.motion.normal
        easing.type: Tokens.motion.easing
    }

    TextMetrics {
        id: measure
        text: line.text
        font: now.font
    }
    FontMetrics {
        id: metrics
        font: now.font
    }

    Text {
        visible: line.turned < 1
        width: line.width
        y: Motion.reduced ? 0 : -line.height * 0.8 * line.turned
        opacity: 1 - line.turned
        text: line.previous
        textFormat: Text.PlainText
        elide: line.elide
        color: line.color
        font: now.font
        Accessible.ignored: true
    }
    Text {
        id: now
        width: line.width
        y: Motion.reduced ? 0 : line.height * 0.8 * (1 - line.turned)
        opacity: line.turned
        text: line.current
        textFormat: Text.PlainText
        elide: line.elide
        color: line.color
        font.family: Tokens.font.family
        Accessible.ignored: true
    }
}
