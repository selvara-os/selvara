/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Effects
import org.@DISTRO_ID@.design

// The picture behind the login and lock screens, blurred and dimmed the
// way macOS does it, so nothing drawn in the wallpaper competes with the
// clock and the password field (ADR-0152).
Item {
    id: backdrop

    property url source

    Rectangle {
        anchors.fill: parent
        color: ImageTokens.backdrop
    }
    Image {
        id: picture
        anchors.fill: parent
        source: backdrop.source
        // The blur hides detail: a smaller decode is enough and cheaper.
        sourceSize: Qt.size(Math.max(1, width / 4), Math.max(1, height / 4))
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        visible: false
    }
    MultiEffect {
        anchors.fill: parent
        source: picture
        visible: picture.status === Image.Ready
        autoPaddingEnabled: false
        blurEnabled: true
        blurMax: 64
        blur: 1.0
        blurMultiplier: 1.0
        saturation: 0.15
    }
    Rectangle {
        anchors.fill: parent
        color: ImageTokens.scrim
    }
}
