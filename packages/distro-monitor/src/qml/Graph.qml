// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Shapes
import org.@DISTRO_ID@.design

// The last readings of one value: a filled line, optionally a second line.
// The newest reading is at the right. It stands on a line, with no box.
Item {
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

    // Full, half and nothing.
    Repeater {
        model: graph.grid ? 3 : 0
        Rectangle {
            required property int index
            y: Math.round((graph.height - 1) * index / 2)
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
            fillColor: Qt.alpha(Tokens.color.accent, graph.grid ? 0.16 : 0)
            PathPolyline { path: graph.points(graph.series, true) }
        }
        ShapePath {
            strokeColor: graph.series.length > 1 ? Tokens.color.accent : "transparent"
            strokeWidth: graph.grid ? 2 : 1.5
            joinStyle: ShapePath.RoundJoin
            fillColor: "transparent"
            PathPolyline { path: graph.points(graph.series, false) }
        }
        ShapePath {
            strokeColor: graph.second.length > 1 ? Tokens.color.textSecondary : "transparent"
            strokeWidth: 1.5
            joinStyle: ShapePath.RoundJoin
            fillColor: "transparent"
            PathPolyline { path: graph.points(graph.second, false) }
        }
    }
}
