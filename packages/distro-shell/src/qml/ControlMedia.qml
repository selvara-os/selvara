/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import QtQuick.Window

import org.kde.kirigami as Kirigami

import org.@DISTRO_ID@.design

import ShellPrivate

// Now playing in the control center: the artwork and its colour, what
// plays, how far it is, and the transport.
Rectangle {
    id: card

    // The panel is open and shows what plays now.
    property bool live: false

    // One height for every track: with or without artwork and a
    // known length.
    implicitHeight: media.implicitHeight + Tokens.spacing.m * 2 + progress.height + Tokens.spacing.s
    radius: Tokens.radius.tile
    color: Tokens.color.control

    ArtworkAccent {
        id: artwork
        source: card.live && MediaPlayer.available ? MediaPlayer.artUrl : ""
    }
    // The place in the track is asked for only while this panel shows it.
    Timer {
        running: card.live && MediaPlayer.playing && MediaPlayer.length > 0
        interval: 1000
        repeat: true
        triggeredOnStart: true
        onTriggered: MediaPlayer.refreshPosition()
    }
    // The artwork's colour, carried over from one track to the next.
    Rectangle {
        id: tint
        property color last: "transparent"
        readonly property color found: artwork.found ? artwork.color : last
        onFoundChanged: if (artwork.found)
            last = artwork.color
        anchors.fill: parent
        radius: parent.radius
        color: Qt.alpha(found, found.a > 0 ? 0.16 : 0)
        Behavior on color {
            ColorAnimation { duration: Tokens.motion.normal }
        }
    }

    Rectangle {
        id: progress
        opacity: MediaPlayer.length > 0 ? 1 : 0
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: Tokens.spacing.m
        height: 4
        radius: 2
        color: Qt.alpha(Tokens.color.text, 0.16)
        Accessible.role: Accessible.ProgressBar
        Accessible.name: i18nc("@info:accessibility", "Position in the track")
        Rectangle {
            width: Math.round(parent.width * Math.max(0, Math.min(1, MediaPlayer.length > 0 ? MediaPlayer.position / MediaPlayer.length : 0)))
            height: parent.height
            radius: parent.radius
            color: Tokens.color.accent
            Behavior on width {
                enabled: card.live && Tokens.motion.enabled && !Motion.reduced
                NumberAnimation { duration: Tokens.motion.normal; easing.type: Tokens.motion.easing }
            }
        }
        TapHandler {
            enabled: MediaPlayer.canSeek
            margin: Tokens.spacing.s
            onTapped: point => MediaPlayer.setPosition(Math.max(0, Math.min(1, point.position.x / progress.width)) * MediaPlayer.length)
        }
    }

    RowLayout {
        id: media
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: Tokens.spacing.m
        spacing: Tokens.spacing.m

        // The artwork's place is always there; the old picture stays
        // until the new one is ready. Without a picture (none, still
        // loading, or one that failed) a soft tile with a note stands in,
        // never an empty or black square.
        Item {
            id: art
            Layout.preferredWidth: Math.round(Tokens.size.iconLarge * 1.25)
            Layout.preferredHeight: Layout.preferredWidth

            readonly property bool hasCover: cover.status === Image.Ready
            // The cover's corners are cut once, on the processor, by the
            // rounded image provider: a plain clip does not round an Image,
            // and a mask effect is not there without graphics acceleration.
            readonly property string coverFile: {
                const url = MediaPlayer.artUrl.toString();
                return url.startsWith("file://") ? decodeURIComponent(url.substring(7)) : "";
            }

            Rectangle {
                id: tile
                anchors.fill: parent
                radius: Tokens.radius.tile
                color: Qt.alpha(Tokens.color.text, 0.1)
                opacity: art.hasCover ? 0 : 1
                visible: opacity > 0
                Behavior on opacity {
                    enabled: Tokens.motion.enabled
                    NumberAnimation { duration: Tokens.motion.normal; easing.type: Tokens.motion.easing }
                }
                Kirigami.Icon {
                    anchors.centerIn: parent
                    width: Math.round(Tokens.size.iconLarge * 0.7)
                    height: width
                    source: "audio-x-generic-symbolic"
                    isMask: true
                    color: Tokens.color.textSecondary
                    Accessible.ignored: true
                }
            }
            Image {
                id: cover
                anchors.fill: parent
                source: art.coverFile.length > 0 ? "image://rounded/" + Tokens.radius.tile + "/" + Math.round(art.width) + "/" + encodeURIComponent(art.coverFile)
                    : MediaPlayer.artUrl
                sourceSize: Qt.size(128, 128)
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                retainWhileLoading: true
                // The cover settles a little smaller while paused, and a
                // new one comes forward.
                scale: Motion.reduced || MediaPlayer.playing ? 1 : 0.9
                Behavior on scale {
                    enabled: Tokens.motion.enabled
                    NumberAnimation { duration: Tokens.motion.slow; easing.type: Tokens.motion.easingEmphasized }
                }
                onSourceChanged: if (card.live && Tokens.motion.enabled)
                    coverArrives.restart()
                NumberAnimation on opacity {
                    id: coverArrives
                    running: false
                    from: 0.2
                    to: 1
                    duration: Tokens.motion.slow
                }
            }
        }

        ColumnLayout {
            id: titles
            Layout.fillWidth: true
            spacing: 0
            // A new track rises into the place of the old one.
            readonly property string track: MediaPlayer.title
            onTrackChanged: if (visible && Window.window && Window.window.visible) trackEntrance.play()
            opacity: trackEntrance.opacity
            transform: Translate {
                y: trackEntrance.offset
            }
            Entrance {
                id: trackEntrance
            }
            Text {
                Layout.fillWidth: true
                text: !MediaPlayer.available ? i18nc("@info:status no music or video plays", "Nothing is playing")
                    : MediaPlayer.title || MediaPlayer.identity || i18nc("@info:status something plays that has no name", "Playing")
                wrapMode: Text.Wrap
                maximumLineCount: 2
                elide: Text.ElideRight
                textFormat: Text.PlainText
                color: Tokens.color.text
                font.family: Tokens.font.family
                font.pixelSize: Tokens.font.label
                font.weight: Tokens.font.medium
            }
            Text {
                Layout.fillWidth: true
                visible: text.length > 0
                text: MediaPlayer.artist
                elide: Text.ElideRight
                textFormat: Text.PlainText
                color: Tokens.color.textSecondary
                font.family: Tokens.font.textFamily
                font.pixelSize: Tokens.font.caption
            }
        }

        // The three transport buttons take only what their symbols
        // need, so the title gets the rest of the row.
        Row {
            spacing: Tokens.spacing.xxs
            // The play button is the larger one: the other two stand at its
            // middle, not along its top.
            Layout.alignment: Qt.AlignVCenter
            height: playButton.implicitHeight

            QQC2.ToolButton {
                anchors.verticalCenter: parent.verticalCenter
                id: previousSkip
                icon.name: "media-skip-backward-symbolic"
                transform: Translate {
                    id: previousSkipLean
                }
                SequentialAnimation {
                    id: previousSkipNudge
                    NumberAnimation { target: previousSkipLean; property: "x"; to: -1 * Tokens.spacing.xs; duration: Tokens.motion.fast; easing.type: Tokens.motion.easing }
                    NumberAnimation { target: previousSkipLean; property: "x"; to: 0; duration: Tokens.motion.normal; easing.type: Tokens.motion.easingEmphasized }
                }
                padding: Tokens.spacing.s
                Accessible.name: i18nc("@action:button", "Previous")
                onClicked: {
                    if (Tokens.motion.enabled && !Motion.reduced)
                        previousSkipNudge.restart();
                    MediaPlayer.previous();
                }
            }
            QQC2.ToolButton {
                id: playButton
                anchors.verticalCenter: parent.verticalCenter
                icon.name: MediaPlayer.playing ? "media-playback-pause-symbolic" : "media-playback-start-symbolic"
                highlighted: true
                padding: Tokens.spacing.s
                icon.width: Tokens.size.iconSmall + 6
                icon.height: Tokens.size.iconSmall + 6
                // Play turns into pause instead of being swapped.
                contentItem: Item {
                    implicitWidth: playButton.icon.width
                    implicitHeight: playButton.icon.height
                    scale: playButton.press
                    MorphIcon {
                        anchors.centerIn: parent
                        width: playButton.icon.width
                        height: playButton.icon.height
                        source: playButton.icon.name
                        color: playButton.foreground
                    }
                }
                Accessible.name: MediaPlayer.playing ? i18nc("@action:button", "Pause") : i18nc("@action:button", "Play")
                onClicked: MediaPlayer.playPause()
            }
            QQC2.ToolButton {
                anchors.verticalCenter: parent.verticalCenter
                id: nextSkip
                icon.name: "media-skip-forward-symbolic"
                transform: Translate {
                    id: nextSkipLean
                }
                SequentialAnimation {
                    id: nextSkipNudge
                    NumberAnimation { target: nextSkipLean; property: "x"; to: 1 * Tokens.spacing.xs; duration: Tokens.motion.fast; easing.type: Tokens.motion.easing }
                    NumberAnimation { target: nextSkipLean; property: "x"; to: 0; duration: Tokens.motion.normal; easing.type: Tokens.motion.easingEmphasized }
                }
                padding: Tokens.spacing.s
                Accessible.name: i18nc("@action:button", "Next")
                onClicked: {
                    if (Tokens.motion.enabled && !Motion.reduced)
                        nextSkipNudge.restart();
                    MediaPlayer.next();
                }
            }
        }
    }
}
