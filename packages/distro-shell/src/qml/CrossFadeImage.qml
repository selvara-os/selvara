/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick

import org.@DISTRO_ID@.design

// A picture that changes by cross-fade. The picture in use stays until the
// next one is loaded, which then fades in over it: a change of wallpaper or
// of the light or dark theme is never a flash of what is behind. The first
// picture fades in the same way.
Item {
    id: root

    property url source
    property int fillMode: Image.PreserveAspectCrop
    property size sourceSize: Qt.size(0, 0)
    // The picture on screen, once the last change has finished.
    readonly property url shown: current.source
    readonly property bool fading: fadeIn.running

    function releaseIncomingIfReady() {
        // Not while a fade runs: at its end it hands its picture over, and
        // an empty one would leave nothing on screen.
        if (!fadeIn.running && current.status === Image.Ready && current.source === incoming.source && incoming.opacity === 1) {
            incoming.opacity = 0;
            incoming.source = "";
        }
    }

    onSourceChanged: {
        if (source.toString().length > 0 && source !== incoming.source) {
            fadeIn.stop();
            incoming.opacity = 0;
            incoming.source = source;
            // A picture still in memory is ready at once, and when the one
            // before it was ready too its status does not change.
            if (incoming.status === Image.Ready && !fadeIn.running) {
                fadeIn.restart();
            }
        }
    }
    Component.onCompleted: {
        if (source.toString().length > 0) {
            incoming.source = source;
        }
    }

    Image {
        id: current
        anchors.fill: parent
        fillMode: root.fillMode
        asynchronous: true
        sourceSize: root.sourceSize
        // Once the incoming picture has faded in, the same file is loaded
        // here and the incoming one is cleared: the picture does not change.
        onStatusChanged: root.releaseIncomingIfReady()
    }

    Image {
        id: incoming
        anchors.fill: parent
        fillMode: root.fillMode
        asynchronous: true
        sourceSize: root.sourceSize
        opacity: 0
        onStatusChanged: {
            // Read again at another size (the screen told its scale late), a
            // picture that has faded in already does not fade once more.
            if (status === Image.Ready && opacity < 1) {
                fadeIn.restart();
            }
        }
        NumberAnimation {
            id: fadeIn
            target: incoming
            property: "opacity"
            to: 1
            duration: Tokens.motion.slow
            easing.type: Tokens.motion.easing
            onFinished: {
                if (incoming.source.toString().length > 0) {
                    current.source = incoming.source;
                    root.releaseIncomingIfReady();
                }
            }
        }
    }
}
