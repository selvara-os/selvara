/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick

import org.kde.kirigami as Kirigami

import org.@DISTRO_ID@.design

// What shows above a dock icon while the wheel changes the volume of its
// application (Whisper, ADR-0475): a speaker symbol and a level bar. It is
// drawn inside the pill the dock puts where the application's name is, so
// the dock does not move. Monochrome: a level is not a state.
Item {
    id: level

    // The application and its volume, 0 to 100.
    property string appName: ""
    property int percent: 0
    property bool muted: false

    // The bar follows the number with the micro spring (an instant change
    // at the Minimal animation level).
    property real fraction: muted ? 0 : percent / 100
    Spring on fraction {
        preset: Motion.micro
    }

    readonly property string symbol: muted || percent <= 0 ? "audio-volume-muted"
        : percent < 34 ? "audio-volume-low" : percent < 67 ? "audio-volume-medium" : "audio-volume-high"

    implicitWidth: Tokens.size.iconSmall + Tokens.spacing.s + track.width
    implicitHeight: Tokens.size.iconSmall

    Accessible.role: Accessible.ProgressBar
    Accessible.name: i18nc("@info:whatsthis accessible name of the volume of one application", "Volume of %1", appName)
    Accessible.description: muted ? i18nc("@info:status", "Muted") : i18nc("@info:whatsthis percent of the volume", "%1 percent", percent)

    Kirigami.Icon {
        id: icon
        width: Tokens.size.iconSmall
        height: width
        anchors.verticalCenter: parent.verticalCenter
        source: level.symbol
        isMask: true
        color: Tokens.color.text
    }
    Rectangle {
        id: track
        x: icon.width + Tokens.spacing.s
        anchors.verticalCenter: parent.verticalCenter
        width: Tokens.spacing.huge * 2
        height: Tokens.spacing.xs + Tokens.spacing.xxs
        radius: height / 2
        color: Tokens.color.textTertiary

        Rectangle {
            width: Math.max(parent.height, parent.width * Math.max(0, Math.min(1, level.fraction)))
            height: parent.height
            radius: height / 2
            color: Tokens.color.text
            visible: level.fraction > 0
        }
    }
}
