/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Controls
import QtQuick.Effects
import QtQuick.Shapes
import org.kde.plasma.private.mpris as Mpris
import org.@DISTRO_ID@.design

// The music that plays, on the lock screen only (Nightly 2.2): the cover, the
// title and artist, and previous, play or pause and next for the current
// MPRIS player. Nothing shows while nothing plays or is paused on a track.
// The buttons only drive the player; they cannot open anything, so nothing
// else is reachable without unlocking. The cover is shown only when it is a
// file on this computer (ADR-0492): a remote address is never loaded.
// Loaded apart from LockScreen.qml, so a system without the MPRIS module
// shows no controls and the lock screen is otherwise unchanged.
Item {
    id: media

    property string previousText: "Previous track"
    property string playText: "Play"
    property string pauseText: "Pause"
    property string nextText: "Next track"
    property string nowPlayingText: "Now playing"

    readonly property var player: model.currentPlayer
    readonly property bool playing: !!player && player.playbackStatus === Mpris.PlaybackStatus.Playing
    readonly property bool paused: !!player && player.playbackStatus === Mpris.PlaybackStatus.Paused
    readonly property string cover: {
        const art = player ? String(player.artUrl) : "";
        return art.startsWith("file://") ? art : "";
    }

    readonly property bool shown: playing || paused
    visible: shown
    implicitWidth: 440
    implicitHeight: 64

    // Mpris2Model, which has the current player; MultiplexerModel is a list
    // without that property, so nothing was ever shown here.
    Mpris.Mpris2Model {
        id: model
    }

    Accessible.role: Accessible.Grouping
    Accessible.name: media.nowPlayingText + ": " + (player ? player.track + " " + player.artist : "")

    Rectangle {
        anchors.fill: parent
        radius: height / 2
        color: ImageTokens.fill
        border.width: 1
        border.color: ImageTokens.stroke
    }

    Rectangle {
        id: art
        x: 8
        anchors.verticalCenter: parent.verticalCenter
        width: 48
        height: 48
        radius: height / 2
        color: ImageTokens.fillHover
        Image {
            id: picture
            anchors.fill: parent
            source: media.cover
            sourceSize: Qt.size(96, 96)
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            visible: false
        }
        // Clipping does not follow rounded corners: the cover is drawn
        // through a round mask.
        Rectangle {
            id: round
            anchors.fill: parent
            radius: height / 2
            visible: false
            layer.enabled: true
        }
        MultiEffect {
            anchors.fill: parent
            source: picture
            maskEnabled: true
            maskSource: round
            maskThresholdMin: 0.5
            maskSpreadAtMin: 1
            visible: picture.status === Image.Ready
        }
        // Without a cover: a note.
        Shape {
            anchors.centerIn: parent
            width: 24
            height: 24
            visible: media.cover.length === 0
            ShapePath {
                fillColor: ImageTokens.textTertiary
                strokeColor: "transparent"
                PathSvg { path: "M9 3 L21 1 L21 17 A3.5 3.5 0 1 1 19 13.8 L19 5.4 L11 6.9 L11 19 A3.5 3.5 0 1 1 9 15.8 Z" }
            }
        }
    }

    Column {
        anchors.left: art.right
        anchors.leftMargin: 14
        anchors.right: levels.left
        anchors.rightMargin: 10
        anchors.verticalCenter: parent.verticalCenter
        spacing: 2
        Text {
            width: parent.width
            text: media.player ? media.player.track : ""
            color: ImageTokens.text
            elide: Text.ElideRight
            font.family: ImageTokens.font.family
            font.pixelSize: ImageTokens.font.body
            font.weight: ImageTokens.font.semibold
        }
        Text {
            width: parent.width
            text: media.player ? media.player.artist : ""
            visible: text.length > 0
            color: ImageTokens.textSecondary
            elide: Text.ElideRight
            font.family: ImageTokens.font.family
            font.pixelSize: ImageTokens.font.caption
        }
    }

    // A round transport button with a drawn glyph.
    component Transport: AbstractButton {
        id: button
        property string glyph
        property real glyphWidth: 17
        property bool enabledByPlayer: true
        width: 40
        height: 40
        hoverEnabled: true
        focusPolicy: Qt.TabFocus
        enabled: enabledByPlayer
        opacity: enabled ? 1 : 0.4
        Accessible.name: text
        background: Rectangle {
            radius: width / 2
            color: button.down ? ImageTokens.fillPressed : button.hovered ? ImageTokens.fillHover : "transparent"
            border.width: button.visualFocus ? 2 : 0
            border.color: ImageTokens.strokeStrong
        }
        contentItem: Item {
            // Each glyph is drawn 16 high and as wide as it says, centred by
            // those numbers, with rounded corners.
            Shape {
                x: Math.round((button.width - button.glyphWidth) / 2)
                y: Math.round((button.height - 16) / 2)
                preferredRendererType: Shape.CurveRenderer
                ShapePath {
                    fillColor: ImageTokens.text
                    strokeColor: ImageTokens.text
                    strokeWidth: 1.6
                    joinStyle: ShapePath.RoundJoin
                    PathSvg { path: button.glyph }
                }
            }
        }
        Keys.onReturnPressed: clicked()
        Keys.onEnterPressed: clicked()
    }

    // The level bars: they move while the track plays and rest low when it
    // is paused or motion is reduced. Only their scale changes.
    Row {
        id: levels
        anchors.right: buttons.left
        anchors.rightMargin: 8
        anchors.verticalCenter: parent.verticalCenter
        height: 18
        spacing: 3
        Accessible.ignored: true
        Repeater {
            model: 4
            Rectangle {
                id: bar
                required property int index
                width: 3
                height: levels.height
                radius: 1.5
                color: ImageTokens.accent
                property real level: 0.3
                transform: Scale { origin.y: bar.height / 2; yScale: bar.level }
                SequentialAnimation {
                    running: media.playing && media.visible && Appearance.animationLevel === Appearance.Full
                    loops: Animation.Infinite
                    onRunningChanged: if (!running) bar.level = 0.3
                    NumberAnimation { target: bar; property: "level"; to: 0.4 + (bar.index % 2) * 0.2; duration: 260 + bar.index * 60; easing.type: Easing.InOutSine }
                    NumberAnimation { target: bar; property: "level"; to: 1; duration: 340 - bar.index * 40; easing.type: Easing.InOutSine }
                }
            }
        }
    }

    Row {
        id: buttons
        anchors.right: parent.right
        anchors.rightMargin: 12
        anchors.verticalCenter: parent.verticalCenter
        spacing: 2
        Transport {
            text: media.previousText
            glyphWidth: 17
            glyph: "M0 0 L3 0 L3 16 L0 16 Z M17 0 L17 16 L5 8 Z"
            enabledByPlayer: !!media.player && media.player.canGoPrevious
            onClicked: media.player.Previous()
        }
        Transport {
            text: media.playing ? media.pauseText : media.playText
            glyph: media.playing ? "M0 0 L5 0 L5 16 L0 16 Z M10 0 L15 0 L15 16 L10 16 Z"
                                 : "M2 0 L16 8 L2 16 Z"
            glyphWidth: media.playing ? 15 : 16
            enabledByPlayer: !!media.player && (media.playing ? media.player.canPause : media.player.canPlay)
            onClicked: media.player.PlayPause()
        }
        Transport {
            text: media.nextText
            glyphWidth: 17
            glyph: "M0 0 L12 8 L0 16 Z M14 0 L17 0 L17 16 L14 16 Z"
            enabledByPlayer: !!media.player && media.player.canGoNext
            onClicked: media.player.Next()
        }
    }
}
