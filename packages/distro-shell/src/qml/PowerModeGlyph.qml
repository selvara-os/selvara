/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Shapes

import org.@DISTRO_ID@.design

// The symbol of a power mode, drawn here so that it sits exactly in the
// middle of its square: a leaf for Power saver, a half-filled ring for
// Balanced, a bolt for Performance. The icon theme's own symbols are drawn
// off-centre in their boxes (the gauge sits low), which showed in the pill.
// 24 by 24 grid, every symbol centred on (12, 12).
Item {
    id: glyph

    // "power-saver", "balanced" or "performance".
    property string mode: "balanced"
    property color color: Tokens.color.text

    implicitWidth: 18
    implicitHeight: 18

    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer
        layer.enabled: false

        // The scale of the 24 grid to the item.
        transform: Scale {
            xScale: glyph.width / 24
            yScale: glyph.height / 24
        }

        // Power saver: a leaf.
        ShapePath {
            fillColor: glyph.mode === "power-saver" ? glyph.color : "transparent"
            strokeColor: "transparent"
            PathSvg {
                path: glyph.mode === "power-saver"
                    ? "M19.5 4.5 C11 4.5 5.5 9 5.5 15 C5.5 16.8 6.2 18.2 7.3 19.2 C7.9 14.6 10.8 11.2 15.5 9.2 C12.2 11.8 9.9 15.4 9.4 19.6 C9.9 19.7 10.4 19.7 11 19.7 C16.2 19.7 19.5 14.6 19.5 4.5 Z"
                    : ""
            }
        }
        // Balanced: a ring with its left half filled.
        ShapePath {
            fillColor: glyph.mode === "balanced" ? glyph.color : "transparent"
            strokeColor: glyph.mode === "balanced" ? glyph.color : "transparent"
            strokeWidth: 2
            PathSvg {
                path: glyph.mode === "balanced" ? "M12 4 A8 8 0 0 0 12 20 Z" : ""
            }
        }
        ShapePath {
            fillColor: "transparent"
            strokeColor: glyph.mode === "balanced" ? glyph.color : "transparent"
            strokeWidth: 2
            PathSvg {
                path: glyph.mode === "balanced" ? "M12 4 A8 8 0 1 1 11.99 4 Z" : ""
            }
        }
        // Performance: a bolt.
        ShapePath {
            fillColor: glyph.mode === "performance" ? glyph.color : "transparent"
            strokeColor: "transparent"
            PathSvg {
                path: glyph.mode === "performance" ? "M13.2 2.5 L5.5 13.4 H11 L10 21.5 L18.5 10.4 H13 Z" : ""
            }
        }
    }
}
