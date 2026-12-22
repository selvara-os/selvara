/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Effects
import QtMultimedia
import org.@DISTRO_ID@.design
import "ui"

// The picture of one slide (ADR-0426): a picture of the real system, and
// over it the slide's video, muted and looping, when it has one that plays.
// The video lives only while the slide is on screen: a slide that was left
// holds no decoder and no memory, which matters on a 4 GB computer that is
// also copying the system.
Item {
    id: media

    // The compressed video; empty when there is none.
    property url source
    // The picture shown until a video plays.
    property url picture
    property string title
    // The slide is the one on show.
    property bool current: true

    // The video could not be played: the picture stays.
    property bool broken: false
    readonly property bool hasVideo: source.toString().length > 0 && !broken
    readonly property real shown: player.item ? player.item.shown : 0

    Accessible.role: Accessible.Graphic
    Accessible.name: title

    Image {
        anchors.fill: parent
        visible: media.shown < 1
        source: media.picture
        fillMode: Image.PreserveAspectFit
        asynchronous: true
        smooth: true
        mipmap: true
    }

    // The video, loaded only for the slide on show.
    Loader {
        id: player
        anchors.fill: parent
        active: media.current && media.hasVideo
        sourceComponent: Item {
            id: holder
            // The first picture has come: before it, the picture stays.
            property bool started: false
            // How much of the video shows: 0 until the first picture.
            readonly property real shown: video.opacity

            MediaPlayer {
                id: movie
                source: media.source
                videoOutput: video
                loops: MediaPlayer.Infinite
                onPositionChanged: ms => { if (ms > 0) holder.started = true; }
                // No audio output: the video is silent by construction.
                onErrorOccurred: (error, message) => {
                    console.debug("Slide video", media.source, "cannot be played:", message);
                    media.broken = true;
                }
                Component.onCompleted: Tokens.motion.enabled ? play() : pause()
            }
            Item {
                id: corners
                anchors.fill: parent
                visible: false
                layer.enabled: true
                Rectangle {
                    anchors.fill: parent
                    radius: Style.radiusL
                }
            }
            VideoOutput {
                id: video
                anchors.fill: parent
                fillMode: VideoOutput.PreserveAspectCrop
                opacity: holder.started || (!Tokens.motion.enabled && movie.mediaStatus === MediaPlayer.BufferedMedia) ? 1 : 0
                layer.enabled: true
                layer.effect: MultiEffect {
                    maskEnabled: true
                    maskSource: corners
                }
                Behavior on opacity {
                    NumberAnimation { duration: Style.normal }
                }
            }
        }
    }
}
