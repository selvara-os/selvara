/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick

import org.@DISTRO_ID@.design

// The logo's three rings and its centre dot, drawn as far as the session's
// opening has gone (ADR-0496, ADR-0502): each ring grows from its start
// along its own arc, then the dot appears. The geometry is the logo's
// (@DISTRO_ID@-logo.svg, a 200 unit square): rings of radius 70, 52 and 34
// with a 10 unit round-capped stroke, open by the gap the logo leaves and
// turned by -30, 60 and 150 degrees, and a dot of radius 12. The colours are
// the canvas's: the rings in the light of the text on the black, the dot in
// the brand green.
Item {
    id: rings

    // How much of each ring is drawn, 0 to 1, and the dot's size, 0 to 1
    // (a little more while it overshoots).
    property real first: 0
    property real second: 0
    property real third: 0
    property real dot: 0

    readonly property real unit: width / 200

    onFirstChanged: canvas.requestPaint()
    onSecondChanged: canvas.requestPaint()
    onThirdChanged: canvas.requestPaint()
    onWidthChanged: canvas.requestPaint()

    Canvas {
        id: canvas
        anchors.fill: parent
        renderTarget: Canvas.Image

        // radius, the arc's length in degrees (the logo's dash over the
        // circle), its start in degrees, its opacity.
        readonly property var arcs: [
            [70, 380 / (2 * Math.PI * 70) * 360, -30, 1.0],
            [52, 280 / (2 * Math.PI * 52) * 360, 60, 0.8],
            [34, 180 / (2 * Math.PI * 34) * 360, 150, 0.6],
        ]

        onPaint: {
            const ctx = getContext("2d");
            ctx.reset();
            ctx.lineCap = "round";
            ctx.lineWidth = 10 * rings.unit;
            ctx.strokeStyle = ImageTokens.text;
            const drawn = [rings.first, rings.second, rings.third];
            for (let i = 0; i < arcs.length; ++i) {
                const amount = Math.max(0, Math.min(1, drawn[i]));
                if (amount <= 0)
                    continue;
                const start = arcs[i][2] * Math.PI / 180;
                const sweep = arcs[i][1] * Math.PI / 180 * amount;
                ctx.globalAlpha = arcs[i][3];
                ctx.beginPath();
                // Clockwise on the screen, as the SVG circle runs.
                ctx.arc(width / 2, height / 2, arcs[i][0] * rings.unit, start, start + sweep, false);
                ctx.stroke();
            }
        }
    }

    Rectangle {
        anchors.centerIn: parent
        width: 24 * rings.unit
        height: width
        radius: width / 2
        color: Tokens.color.brand
        scale: Math.max(0, rings.dot)
        visible: rings.dot > 0
    }
}
