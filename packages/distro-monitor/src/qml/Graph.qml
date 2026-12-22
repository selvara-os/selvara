// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Shapes
import org.@DISTRO_ID@.design

// The last readings of one value: a filled line, optionally a second line.
// The newest reading is at the right.
Rectangle {
    id: graph

    property var series: []
    property var second: []
    property real maximum: 100
    property int length: 60
    property bool grid: true

    function points(values, closed) {
        const result = [];
        const stepX = width / (length - 1);
        const first = length - values.length;
        for (let i = 0; i < values.length; ++i) {
            const share = Math.max(0, Math.min(1, values[i] / Math.max(1e-9, maximum)));
            result.push(Qt.point((first + i) * stepX, height - 1 - share * (height - 2)));
        }
        if (closed && result.length > 0) {
            result.push(Qt.point(width, height));
            result.push(Qt.point(first * stepX, height));
            result.push(result[0]);
        }
        return result.length > 0 ? result : [Qt.point(0, height)];
    }

    color: Tokens.color.surface1
    radius: Tokens.radius.tile
    border.width: 1
    border.color: Tokens.color.border
    clip: true

    Repeater {
        model: graph.grid ? 3 : 0
        Rectangle {
            required property int index
            y: Math.round(graph.height * (index + 1) / 4)
            width: graph.width
            height: 1
            color: Tokens.color.separator
        }
    }

    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeColor: "transparent"
            fillColor: Qt.alpha(Tokens.color.accent, 0.18)
            PathPolyline { path: graph.points(graph.series, true) }
        }
        ShapePath {
            strokeColor: Tokens.color.accent
            strokeWidth: 1.5
            fillColor: "transparent"
            PathPolyline { path: graph.points(graph.series, false) }
        }
        ShapePath {
            strokeColor: graph.second.length > 0 ? Tokens.color.text : "transparent"
            strokeWidth: 1
            fillColor: "transparent"
            PathPolyline { path: graph.points(graph.second, false) }
        }
    }
}
