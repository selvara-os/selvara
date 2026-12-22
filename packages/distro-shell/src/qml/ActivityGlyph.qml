/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick

import org.@DISTRO_ID@.design

import ShellPrivate

// The picture of a live activity, in the pill, in its bubble and on the
// popover's cards: the music's artwork, a ring of progress around a symbol,
// the recording's red dot, or a symbol on a ground of its colour. arrive()
// plays its entrance: a pop, and a ripple for an event.
Item {
    id: glyph

    // The pill (TaskbarActivity.qml), which knows the activities.
    property Item pill: null
    // The activity, as the pill names it.
    property string key
    // On screen: nothing moves otherwise.
    property bool live: true

    readonly property var agent: !pill ? null : kind === "agents" ? pill.agentSession
        : kind === "agentdone" ? pill.finishedTurn : null
    readonly property string kind: pill ? pill.kindOf(key) : ""
    readonly property color tint: pill ? pill.accentOf(key) : Tokens.color.accent
    readonly property real progress: pill ? pill.progressOf(key) : -1
    readonly property bool ringed: progress >= 0 && kind !== "media" && kind !== "osd"
    readonly property string artSource: kind === "media" ? frozenArt : ""
    property string frozenArt: ""
    Binding {
        target: glyph
        property: "frozenArt"
        value: MediaPlayer.artUrl.toString()
        when: glyph.live && glyph.kind === "media"
        restoreMode: Binding.RestoreNone
    }

    // The artwork as a disc (the bubble), else with rounded corners.
    property bool circular: false

    implicitWidth: Tokens.size.activityArt
    implicitHeight: implicitWidth

    function arrive() {
        if (!Tokens.motion.enabled || Motion.reduced)
            return;
        pop.restart();
        if (["bluetooth", "charging", "call", "shelf", "done", "lowbattery", "recording"].indexOf(kind) >= 0)
            ripple.restart();
    }

    Item {
        id: body
        anchors.fill: parent

        // The ground of the symbol, and the ring.
        Rectangle {
            visible: glyph.kind !== "media"
            anchors.fill: parent
            anchors.margins: glyph.ringed ? Math.round(glyph.width * 0.14) : 0
            radius: width / 2
            color: Qt.alpha(glyph.tint, 0.22)
        }
        ActivityRing {
            visible: glyph.ringed
            anchors.fill: parent
            thickness: Math.max(2.5, glyph.width * 0.085)
            value: Math.max(0, glyph.progress)
            color: glyph.tint
            animate: glyph.live
        }

        // The artwork, the old one kept until the new one has loaded.
        ActivityArtwork {
            visible: glyph.kind === "media"
            anchors.fill: parent
            source: glyph.artSource
            radius: glyph.circular ? width / 2 : Math.round(width * 0.27)
            fallbackIcon: glyph.kind === "media" ? MediaPlayer.playerIcon : ""
            ground: Qt.alpha(glyph.tint, 0.22)
        }

        // The screen recording: a red dot that beats with the clock.
        Rectangle {
            id: recordDot
            visible: glyph.kind === "recording"
            anchors.centerIn: parent
            width: Math.round(glyph.width * 0.42)
            height: width
            radius: width / 2
            color: ImageTokens.destructive
        }
        SequentialAnimation {
            id: beat
            NumberAnimation { target: recordDot; property: "opacity"; to: 0.35; duration: Tokens.motion.normal }
            NumberAnimation { target: recordDot; property: "opacity"; to: 1; duration: Tokens.motion.slow }
        }
        Connections {
            target: glyph.pill
            enabled: glyph.live && glyph.kind === "recording"
            function onNowChanged() {
                if (Tokens.motion.enabled)
                    beat.restart();
            }
        }

        Image {
            id: agentBrand
            anchors.centerIn: parent
            width: Math.round(glyph.width * 0.6)
            height: width
            fillMode: Image.PreserveAspectFit
            source: glyph.agent && glyph.agent.provider === "opencode"
                ? "qrc:/agent-brand/opencode-logo-transparent-" + (Tokens.dark ? "dark" : "light") + ".svg" : ""
            visible: status === Image.Ready
        }

        MorphIcon {
            visible: glyph.kind !== "recording" && glyph.kind !== "media" && !agentBrand.visible
            anchors.centerIn: parent
            width: Math.round(glyph.width * (glyph.ringed ? 0.46 : 0.6))
            height: width
            source: glyph.pill ? glyph.pill.iconOf(glyph.key) : ""
            color: glyph.tint
        }
    }

    NumberAnimation {
        id: pop
        target: body
        property: "scale"
        from: 0.4
        to: 1
        duration: Tokens.motion.slow
        easing.type: Tokens.motion.easingEmphasized
    }

    // One ring that leaves the symbol, for something that has just begun.
    Rectangle {
        id: wavefront
        anchors.fill: parent
        radius: width / 2
        color: "transparent"
        border.width: 2
        border.color: glyph.tint
        opacity: 0
        visible: opacity > 0
    }
    ParallelAnimation {
        id: ripple
        NumberAnimation { target: wavefront; property: "scale"; from: 0.8; to: 1.7; duration: Tokens.motion.slow * 2; easing.type: Easing.OutCubic }
        NumberAnimation { target: wavefront; property: "opacity"; from: 0.8; to: 0; duration: Tokens.motion.slow * 2; easing.type: Easing.OutCubic }
    }
}
