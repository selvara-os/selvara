// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Controls as QQC2

import org.@DISTRO_ID@.design

// How much of a drive or a category is used, for the Storage page, the drive
// entries of the sidebar and the disk pickers (Block 1 item 8). One
// component, one look: a 4 px rounded line, a track that reads against the
// surface under it, a fill in the accent colour, amber above 85% and red
// above 95%. The value is exposed to screen readers and shown in a tooltip,
// so "120 GB free of 500 GB" is never colour alone.
Item {
    id: bar

    // 0 to 1.
    property real share: 0
    // The sentence a screen reader reads and the tooltip shows; the caller
    // makes it from its own numbers, e.g. "120 GB free of 500 GB".
    property string description: ""
    property int thickness: 4

    readonly property bool nearlyFull: share >= 0.95
    readonly property bool gettingFull: share >= 0.85 && !nearlyFull

    implicitWidth: 160
    implicitHeight: thickness
    Accessible.role: Accessible.ProgressBar
    Accessible.name: description
    Accessible.description: description
    // The percentage is in the sentence: Qt's Accessible type has no value
    // property for a plain Item (checked in the 22 Nov VM: it fails to load).

    HoverHandler {
        id: hover
    }
    QQC2.ToolTip {
        visible: hover.hovered && bar.description.length > 0
        text: bar.description
        delay: 400
    }

    Rectangle {
        anchors.fill: parent
        radius: height / 2
        // The track is the text colour at a low alpha, so it reads on the
        // panel and on the card in both themes (more than 3:1 against both).
        color: Qt.alpha(Tokens.color.text, Tokens.dark ? 0.24 : 0.18)
    }
    Rectangle {
        height: parent.height
        width: Math.max(bar.height, Math.round(parent.width * Math.min(1, Math.max(0, bar.share))))
        radius: height / 2
        color: bar.nearlyFull ? Tokens.color.destructiveText
            : bar.gettingFull ? Tokens.color.warning
            : Tokens.color.accent
        Behavior on width {
            enabled: Tokens.motion.enabled
            NumberAnimation {
                duration: Tokens.motion.normal
                easing.type: Tokens.motion.easing
            }
        }
    }
}
