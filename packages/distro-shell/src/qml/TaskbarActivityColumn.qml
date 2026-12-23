/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick

import org.@DISTRO_ID@.design

import ShellPrivate

// The upright form of the live activity pill, for a bar along a side of the
// screen: the picture, then under it the music's waves, a system level as a
// bar that fills from the bottom, or the figure (the time, the share done),
// then the main action (the music's under the pointer or the keyboard). The
// words have no room in a bar this narrow: they stand beside it, in the
// bar's label (TaskbarActivity.sideText). A new activity comes up from
// below.
Item {
    id: column

    required property Item pill
    readonly property string key: pill.key
    readonly property string kind: pill.kindOf(key)
    readonly property bool media: kind === "media"
    readonly property real progress: pill.progressOf(key)
    readonly property bool level: kind === "osd" && progress >= 0
    readonly property string figure: pill.figureOf(key)
    readonly property string actionIcon: media ? (pill.attended ? (MediaPlayer.playing ? "media-playback-pause-symbolic" : "media-playback-start-symbolic") : "")
        : pill.actionIconOf(key)
    readonly property bool controlFocused: action.activeFocus

    implicitWidth: parent ? parent.width : 0
    implicitHeight: content.implicitHeight + Tokens.size.taskbarSpaceS * 2 + Tokens.size.taskbarSpaceXxs

    // Coming up from below as the activity changes; with motion reduced it
    // fades.
    property real arrived: 1
    Behavior on arrived {
        id: arriveMotion
        NumberAnimation {
            duration: Motion.reduced ? Motion.fade : Tokens.motion.normal
            easing.type: Tokens.motion.easing
        }
    }
    onKeyChanged: {
        arriveMotion.enabled = false;
        arrived = Tokens.motion.enabled ? 0 : 1;
        arriveMotion.enabled = Tokens.motion.enabled;
        arrived = 1;
        picture.arrive();
    }

    Column {
        id: content
        anchors.horizontalCenter: parent.horizontalCenter
        y: Tokens.size.taskbarSpaceS + (column.pill.dotRoom > 0 ? Tokens.size.taskbarSpaceXxs : 0)
        spacing: Tokens.size.taskbarSpaceXs
        opacity: column.arrived
        transform: Translate {
            y: Motion.reduced ? 0 : (1 - column.arrived) * Tokens.size.taskbarSpaceM
        }

        // Room for the privacy dots, which stand at the pill's top.
        Item {
            width: 1
            height: column.pill.dotRoom
            visible: column.pill.dotRoom > 0
        }

        ActivityGlyph {
            id: picture
            anchors.horizontalCenter: parent.horizontalCenter
            pill: column.pill
            key: column.key
            live: column.visible && column.pill.shown
        }

        ActivityWaves {
            anchors.horizontalCenter: parent.horizontalCenter
            visible: column.media
            color: column.pill.mediaAccent
            running: visible && column.pill.visible && MediaPlayer.playing && Appearance.animationLevel === Appearance.Full
        }

        // A system level, upright: it fills from the bottom.
        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            visible: column.level
            width: Tokens.size.taskbarSpaceXs + 2
            height: Tokens.size.taskbarButton
            radius: width / 2
            color: Qt.alpha(Tokens.color.text, Tokens.dark ? 0.18 : 0.14)
            Rectangle {
                anchors.bottom: parent.bottom
                width: parent.width
                height: Math.max(width, parent.height * Math.max(0, Math.min(1, column.progress)))
                radius: width / 2
                visible: column.progress > 0
                color: Tokens.color.accent
                Behavior on height {
                    enabled: Tokens.motion.enabled
                    NumberAnimation {
                        duration: Tokens.motion.fast
                        easing.type: Tokens.motion.easing
                    }
                }
            }
        }

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            visible: column.figure.length > 0
            width: Math.min(implicitWidth, column.width - Tokens.size.taskbarSpaceXxs)
            // A long time is made to fit the bar rather than cut.
            fontSizeMode: Text.HorizontalFit
            minimumPixelSize: Tokens.size.taskbarTextUpright - 2
            horizontalAlignment: Text.AlignHCenter
            text: column.figure
            textFormat: Text.PlainText
            color: Tokens.color.text
            font.family: Tokens.font.family
            font.pixelSize: Tokens.size.taskbarTextUpright
            font.weight: Tokens.font.medium
            font.features: Tokens.font.tabular
            Accessible.ignored: true
        }

        PillButton {
            id: action
            anchors.horizontalCenter: parent.horizontalCenter
            visible: column.actionIcon.length > 0
            iconName: column.actionIcon
            label: column.media ? (MediaPlayer.playing ? i18nc("@action:button", "Pause") : i18nc("@action:button", "Play"))
                : column.actionIcon.length > 0 ? column.pill.actionLabelOf(column.key) : ""
            filled: column.media || column.kind === "recording"
            tint: column.media ? column.pill.mediaAccent : Tokens.color.destructive
            iconSize: Math.round(width * 0.5)
            onActivated: column.media ? MediaPlayer.playPause() : column.pill.runAction(column.key)
        }
    }
}
