// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick

import org.@DISTRO_ID@.design

// A line of text that crosses over to its new words instead of switching:
// it fades out, takes the new text, and fades in.
Text {
    id: line

    // What the line should say; the text on screen follows it.
    property string wanted: ""
    property bool arranged: false

    textFormat: Text.PlainText
    wrapMode: Text.WordWrap
    Accessible.name: text

    onWantedChanged: {
        if (!arranged || !Tokens.motion.enabled || !visible) {
            text = wanted;
            return;
        }
        change.restart();
    }
    Component.onCompleted: {
        text = wanted;
        arranged = true;
    }

    SequentialAnimation {
        id: change
        NumberAnimation {
            target: line
            property: "opacity"
            to: 0
            duration: Tokens.motion.fast
            easing.type: Tokens.motion.easing
        }
        ScriptAction {
            script: line.text = line.wanted
        }
        NumberAnimation {
            target: line
            property: "opacity"
            to: 1
            duration: Tokens.motion.normal
            easing.type: Tokens.motion.easing
        }
    }
}
