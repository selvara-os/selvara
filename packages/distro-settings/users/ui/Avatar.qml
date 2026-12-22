// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Effects
import org.@DISTRO_ID@.design

// A round profile picture: the picture when there is one, else the first
// letter of the name on the person's colour (the default).
Item {
    id: avatar

    // The picture's URL; empty for the initial letter.
    property string source
    property string initial: "?"
    property color colorA: Tokens.color.accent
    property color colorB: Tokens.color.accent

    implicitWidth: 88
    implicitHeight: 88

    // The initial letter, also under a picture that is still loading.
    Rectangle {
        anchors.fill: parent
        radius: width / 2
        visible: picture.status !== Image.Ready
        gradient: Gradient {
            orientation: Gradient.Vertical
            GradientStop { position: 0; color: avatar.colorA }
            GradientStop { position: 1; color: avatar.colorB }
        }
        Text {
            anchors.centerIn: parent
            text: avatar.initial
            textFormat: Text.PlainText
            color: "#FFFFFF"
            font.family: Tokens.font.family
            font.pixelSize: avatar.height * 0.46
            font.weight: Tokens.font.semibold
        }
    }

    Image {
        id: picture
        anchors.fill: parent
        source: avatar.source
        cache: false
        asynchronous: true
        smooth: true
        mipmap: true
        fillMode: Image.PreserveAspectCrop
        sourceSize: Qt.size(avatar.width * 2, avatar.height * 2)
        visible: false
        layer.enabled: true
    }
    // The round crop.
    Rectangle {
        id: roundMask
        anchors.fill: parent
        radius: width / 2
        visible: false
        layer.enabled: true
    }
    MultiEffect {
        anchors.fill: parent
        visible: picture.status === Image.Ready
        source: picture
        maskEnabled: true
        maskSource: roundMask
    }

    Rectangle {
        anchors.fill: parent
        radius: width / 2
        color: "transparent"
        border.width: 1
        border.color: Tokens.color.border
    }
}
