/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick

import org.@DISTRO_ID@.design

import ShellPrivate

// The glass background of a shell surface (docs/beta1-spec.md 6.6): the
// neutral fill in the given colour and, over it, the light of the glass
// (its rim, glow, sheen and shade) and its grain, above the area KWin
// blurs behind. With glass off it is a plain rectangle in that colour.
Rectangle {
    id: background

    // Off for surfaces that sit inside another one or draw nothing.
    property bool glass: true
    // For a surface that is dark in both themes.
    property bool dark: Tokens.dark
    // How much of the light of the glass (rim, glow, sheen, grain) shows:
    // the taskbar fades it as it joins the screen's edge, where only a
    // hairline marks its top.
    property real light: 1
    // See GlassArea.span: set while this background changes size on every
    // frame.
    property rect blurSpan: Qt.rect(0, 0, 0, 0)

    readonly property bool glassVisible: glass && Tokens.glass.blur

    Glass {
        anchors.fill: parent
        radius: background.radius
        // The rectangle is the fill.
        fill: "transparent"
        dark: background.dark
        visible: background.glass && background.light > 0
        opacity: background.light
    }

    // Canopy light: the tint of the hour over the glass.
    Rectangle {
        anchors.fill: parent
        radius: background.radius
        visible: background.glassVisible && CanopyLight.active
        color: CanopyLight.glassTint
    }

    GlassArea {
        anchors.fill: parent
        radius: background.radius
        active: background.glassVisible
        span: background.blurSpan
    }
}
