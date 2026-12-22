/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick

import org.kde.kirigami as Kirigami

import org.@DISTRO_ID@.design

// The artwork of the music. The picture on screen stays until the next one
// has loaded, which then fades and grows in over it: skipping tracks never
// shows an empty square. A player that clears its artwork between two
// tracks keeps the old one for a moment.
Item {
    id: art

    property string source
    property string fallbackIcon
    property real radius: Math.round(width * 0.27)
    property color ground: Qt.alpha(Tokens.color.text, 0.10)

    // The layer on top: 0 or 1; -1 with no picture.
    property int front: -1
    property bool ready: false

    function pictureAt(index) {
        return index === 0 ? first : second;
    }
    function load() {
        if (source.length === 0) {
            if (front >= 0)
                grace.restart();
            return;
        }
        grace.stop();
        if (front >= 0 && pictureAt(front).wanted === source) {
            return;
        }
        const next = pictureAt(front === 0 ? 1 : 0);
        next.shownAmount = 0;
        next.wanted = source;
        reveal(next);
    }
    function reveal(item) {
        if (item.wanted !== source || item.status !== Image.Ready)
            return;
        const index = item === first ? 0 : 1;
        if (front === index)
            return;
        const had = front >= 0;
        front = index;
        item.z = 1;
        pictureAt(1 - index).z = 0;
        if (ready && Tokens.motion.enabled && visible) {
            fade.target = item;
            fade.duration = had ? Tokens.motion.slow : Tokens.motion.normal;
            fade.restart();
        } else {
            item.shownAmount = 1;
        }
    }
    function clear() {
        front = -1;
        first.wanted = "";
        second.wanted = "";
    }
    onSourceChanged: if (ready) load()
    Component.onCompleted: {
        load();
        ready = true;
    }

    Timer {
        id: grace
        interval: 1500
        onTriggered: art.clear()
    }
    NumberAnimation {
        id: fade
        property: "shownAmount"
        from: 0
        to: 1
        easing.type: Tokens.motion.easing
    }

    Rectangle {
        anchors.fill: parent
        radius: art.radius
        color: art.ground
        // Also until the picture is really drawn: never an empty place.
        visible: art.front < 0 || art.pictureAt(art.front).shownAmount < 1 || !art.pictureAt(art.front).drawn
        Kirigami.Icon {
            anchors.centerIn: parent
            width: Math.round(art.width * 0.6)
            height: width
            source: art.fallbackIcon
        }
    }

    // Rounded by painting, not by a shader: the corners are round with the
    // software renderer too. It paints once for each picture.
    component Picture: Item {
        id: picture
        property string wanted
        property real shownAmount: 0
        property real radius: 0
        readonly property int status: loader.status
        // The canvas has drawn this picture.
        property bool drawn: false
        // A paint asked for while the bar's window is not on screen yet (the
        // shell just started with music playing) can be lost, and nothing
        // else would ask again before the next track: it is asked for a few
        // times in the first seconds of every picture.
        property int attempts: 0
        Timer {
            interval: 400
            repeat: true
            running: picture.wanted.length > 0 && loader.status === Image.Ready && picture.attempts < 8
            onTriggered: {
                picture.attempts += 1;
                canvas.fetch();
            }
        }
        anchors.fill: parent
        visible: wanted.length > 0
        scale: Motion.reduced ? 1 : 0.9 + 0.1 * shownAmount

        Image {
            id: loader
            visible: false
            asynchronous: true
            source: picture.wanted
            onStatusChanged: if (status === Image.Ready) canvas.fetch()
        }
        Canvas {
            id: canvas
            anchors.fill: parent
            antialiasing: true
            function fetch() {
                if (picture.wanted.length === 0)
                    return;
                if (isImageLoaded(picture.wanted))
                    requestPaint();
                else
                    loadImage(picture.wanted);
            }
            onImageLoaded: requestPaint()
            onAvailableChanged: if (available && loader.status === Image.Ready) fetch()
            onWidthChanged: requestPaint()
            onHeightChanged: requestPaint()
            onVisibleChanged: if (visible) requestPaint()
            onPaint: {
                const context = getContext("2d");
                context.reset();
                if (loader.status !== Image.Ready || !isImageLoaded(picture.wanted) || width <= 0)
                    return;
                // The middle square of the picture, then its four corners cut
                // away (a filled shape has a smooth edge, a clip has not).
                const side = Math.min(loader.implicitWidth, loader.implicitHeight);
                context.drawImage(picture.wanted, (loader.implicitWidth - side) / 2, (loader.implicitHeight - side) / 2, side, side, 0, 0, width, height);
                const r = Math.min(picture.radius, width / 2, height / 2);
                context.globalCompositeOperation = "destination-out";
                context.fillStyle = "black";
                for (const corner of [[0, 0, 1, 1], [width, 0, -1, 1], [width, height, -1, -1], [0, height, 1, -1]]) {
                    const x = corner[0];
                    const y = corner[1];
                    context.beginPath();
                    context.moveTo(x, y);
                    context.lineTo(x + corner[2] * r, y);
                    context.arcTo(x, y, x, y + corner[3] * r, r);
                    context.closePath();
                    context.fill();
                }
                picture.drawn = true;
            }
        }
        onRadiusChanged: canvas.requestPaint()
        onWantedChanged: {
            drawn = false;
            attempts = 0;
            if (loader.status === Image.Ready)
                canvas.fetch();
        }
        onVisibleChanged: if (visible)
            attempts = 0
    }
    Picture {
        id: first
        radius: art.radius
        // The one behind stays whole while the new one comes over it.
        opacity: art.front === 0 ? shownAmount : art.front === 1 && second.shownAmount < 1 ? 1 : 0
        onStatusChanged: art.reveal(first)
    }
    Picture {
        id: second
        radius: art.radius
        opacity: art.front === 1 ? shownAmount : art.front === 0 && first.shownAmount < 1 ? 1 : 0
        onStatusChanged: art.reveal(second)
    }
}
