/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick

import org.@DISTRO_ID@.design

// A ring of progress around a live activity's symbol. It paints only when
// its value, size or colours change: a step forward sweeps there, a step
// back (a minute that starts again, a new timer) is taken at once.
Canvas {
    id: ring

    // From 0 to 1.
    property real value: 0
    property color color: Tokens.color.accent
    property color track: Qt.alpha(Tokens.color.text, Tokens.dark ? 0.16 : 0.12)
    property real thickness: 2.5
    // Off where nothing may move (the card is not on screen).
    property bool animate: true

    property real shown: 0
    readonly property real wanted: Math.max(0, Math.min(1, value))
    onWantedChanged: {
        sweep.stop();
        if (!animate || !visible || !Tokens.motion.enabled || wanted < shown - 0.25) {
            shown = wanted;
            return;
        }
        sweep.from = shown;
        sweep.to = wanted;
        sweep.start();
    }
    NumberAnimation {
        id: sweep
        target: ring
        property: "shown"
        duration: Tokens.motion.normal
        easing.type: Tokens.motion.easing
    }

    antialiasing: true
    onShownChanged: requestPaint()
    onColorChanged: requestPaint()
    onTrackChanged: requestPaint()
    onWidthChanged: requestPaint()
    onHeightChanged: requestPaint()
    onVisibleChanged: if (visible) requestPaint()
    Component.onCompleted: shown = wanted

    onPaint: {
        const context = getContext("2d");
        context.reset();
        const radius = Math.min(width, height) / 2 - thickness / 2;
        if (radius <= 0)
            return;
        context.lineWidth = thickness;
        context.lineCap = "round";
        context.strokeStyle = track;
        context.beginPath();
        context.arc(width / 2, height / 2, radius, 0, Math.PI * 2, false);
        context.stroke();
        if (shown > 0.001) {
            context.strokeStyle = color;
            context.beginPath();
            context.arc(width / 2, height / 2, radius, -Math.PI / 2, -Math.PI / 2 + Math.PI * 2 * shown, false);
            context.stroke();
        }
    }
}
