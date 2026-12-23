/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick

import org.@DISTRO_ID@.design

import ShellPrivate

// What the pill shows of one activity or event: its picture, two lines, the
// figure, and its main action. The pill keeps two of these and crosses from
// one to the other; the one that leaves keeps the words it had.
Item {
    id: face

    property Item pill: null
    property string key
    // The face shown now (the other one is leaving or gone).
    property bool current: false
    // On screen: nothing moves otherwise.
    property bool live: false
    // The pointer or the keyboard is on the pill: the music's buttons show.
    property bool attended: false
    // The keyboard is on one of the buttons.
    readonly property bool controlFocused: previousButton.activeFocus || playButton.activeFocus || nextButton.activeFocus || action.activeFocus

    readonly property string kind: pill ? pill.kindOf(key) : ""
    readonly property bool media: kind === "media"
    readonly property bool level: kind === "osd"
    readonly property bool controls: media && attended && current
    readonly property string actionIcon: pill && !media ? pill.actionIconOf(key) : ""
    readonly property bool stops: kind === "recording"

    property string title: ""
    property string subtitle: ""
    property string figure: ""
    property string widest: ""
    property real progress: -1
    Binding {
        target: face
        property: "title"
        value: face.pill ? face.pill.titleOf(face.key) : ""
        when: face.current && face.key.length > 0
        restoreMode: Binding.RestoreNone
    }
    Binding {
        target: face
        property: "subtitle"
        value: face.pill ? face.pill.subtitleOf(face.key) : ""
        when: face.current && face.key.length > 0
        restoreMode: Binding.RestoreNone
    }
    Binding {
        target: face
        property: "figure"
        value: face.pill ? face.pill.figureOf(face.key) : ""
        when: face.current && face.key.length > 0
        restoreMode: Binding.RestoreNone
    }
    Binding {
        target: face
        property: "widest"
        value: face.pill ? face.pill.widestFigureOf(face.key) : ""
        when: face.current && face.key.length > 0
        restoreMode: Binding.RestoreNone
    }
    Binding {
        target: face
        property: "progress"
        value: face.pill ? face.pill.progressOf(face.key) : -1
        when: face.current && face.key.length > 0
        restoreMode: Binding.RestoreNone
    }

    // The music's face has one width at rest, whatever the track. While it
    // is attended its buttons take the waves' place and the pill opens for
    // them into the empty room beside the applications; what that room does
    // not hold comes from the words, so nothing beside the pill moves.
    property real openRoom: 0
    readonly property real mediaGrowth: Math.max(0, transport.implicitWidth - waves.implicitWidth)
    readonly property real mediaOpened: Math.min(mediaGrowth, Math.max(0, openRoom))
    readonly property real opened: media && controls ? mediaOpened : 0
    readonly property real mediaWordsWidth: Tokens.taskbarPx(120)
    readonly property real mediaWidth: Tokens.size.taskbarArt + Tokens.size.taskbarSpaceS * 2 + mediaWordsWidth + waves.implicitWidth
    property real opening: controls ? 1 : 0
    Behavior on opening {
        enabled: Tokens.motion.enabled
        NumberAnimation {
            duration: Motion.reduced ? 0 : Tokens.motion.normal
            easing.type: Tokens.motion.easing
        }
    }
    readonly property real squeeze: opening * (mediaGrowth - mediaOpened)

    function arrive() {
        picture.arrive();
    }

    implicitWidth: row.implicitWidth
    height: parent ? parent.height : 0

    Row {
        id: row
        anchors.verticalCenter: parent.verticalCenter
        spacing: Tokens.size.taskbarSpaceS

        ActivityGlyph {
            id: picture
            anchors.verticalCenter: parent.verticalCenter
            width: Tokens.size.taskbarArt
            height: width
            pill: face.pill
            key: face.key
            live: face.live && face.current
        }

        // A system level: a bar in the accent, then the figure.
        Rectangle {
            visible: face.level && face.progress >= 0
            anchors.verticalCenter: parent.verticalCenter
            width: Tokens.size.taskbarButton * 2 + Tokens.spacing.l
            height: Tokens.size.taskbarSpaceXs + 2
            radius: height / 2
            color: Qt.alpha(Tokens.color.text, Tokens.dark ? 0.18 : 0.14)
            Rectangle {
                width: Math.max(height, parent.width * Math.max(0, Math.min(1, face.progress)))
                height: parent.height
                radius: height / 2
                visible: face.progress > 0
                color: Tokens.color.accent
                Behavior on width {
                    enabled: Tokens.motion.enabled
                    NumberAnimation {
                        duration: Tokens.motion.fast
                        easing.type: Tokens.motion.easing
                    }
                }
            }
        }

        // The words, then the music's waves; while the music is attended its
        // buttons take the waves' place and the pill opens for them.
        Item {
            id: middle
            visible: !face.level || face.progress < 0
            anchors.verticalCenter: parent.verticalCenter
            implicitWidth: said.implicitWidth
            implicitHeight: said.implicitHeight

            Row {
                id: said
                spacing: Tokens.size.taskbarSpaceS

                Column {
                    id: words
                    anchors.verticalCenter: parent.verticalCenter
                    width: face.media ? face.mediaWordsWidth - face.squeeze
                        : Math.min(Tokens.taskbarPx(face.kind === "call" ? 176 : 140), Math.ceil(Math.max(titleText.implicitWidth, subtitleText.visible ? subtitleText.implicitWidth : 0)))
                    ActivityLine {
                        id: titleText
                        width: parent.width
                        elide: face.kind === "download" ? Text.ElideMiddle : Text.ElideRight
                        text: face.title
                        animate: face.live && face.current
                        font.family: Tokens.font.family
                        font.pixelSize: Tokens.size.taskbarText
                        font.weight: Tokens.font.medium
                    }
                    ActivityLine {
                        id: subtitleText
                        visible: face.subtitle.length > 0 && Tokens.size.taskbarTwoLines
                        width: parent.width
                        text: face.subtitle
                        animate: face.live && face.current
                        color: Tokens.color.textSecondary
                        font.family: Tokens.font.family
                        font.pixelSize: Tokens.size.taskbarTextSmall
                        font.features: Tokens.font.tabular
                    }
                    // The place in the track: a line under the words, moved
                    // by its scale alone.
                    Item {
                        visible: face.media && face.progress >= 0 && Tokens.size.taskbarTwoLines
                        width: parent.width
                        height: 3
                        Rectangle {
                            y: 1
                            width: parent.width
                            height: 2
                            radius: 1
                            color: Qt.alpha(Tokens.color.text, Tokens.dark ? 0.14 : 0.10)
                        }
                        Rectangle {
                            y: 1
                            width: parent.width
                            height: 2
                            radius: 1
                            color: face.pill ? face.pill.mediaAccent : Tokens.color.accent
                            transform: Scale {
                                xScale: Math.max(0, Math.min(1, face.progress))
                            }
                        }
                    }
                }

                Item {
                    visible: face.media
                    anchors.verticalCenter: parent.verticalCenter
                    width: waves.implicitWidth + face.opened + face.squeeze
                    height: Tokens.size.taskbarStatusHeight - Tokens.size.taskbarSpaceXs * 2

                    ActivityWaves {
                        id: waves
                        unit: Tokens.taskbarScale
                        anchors.verticalCenter: parent.verticalCenter
                        opacity: face.controls ? 0 : 1
                        visible: opacity > 0.01
                        color: face.pill ? face.pill.mediaAccent : Tokens.color.accent
                        running: visible && !face.controls && face.media && face.live && face.current && MediaPlayer.playing && Appearance.animationLevel === Appearance.Full
                        Behavior on opacity {
                            enabled: Tokens.motion.enabled
                            NumberAnimation {
                                duration: Tokens.motion.fast
                            }
                        }
                    }
                    Row {
                        id: transport
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Tokens.size.taskbarSpaceXxs
                        visible: opacity > 0.01
                        enabled: face.controls
                        opacity: face.controls ? 1 : 0
                        Behavior on opacity {
                            enabled: Tokens.motion.enabled
                            NumberAnimation {
                                duration: Tokens.motion.normal
                            }
                        }
                        transform: Translate {
                            y: Motion.reduced ? 0 : (1 - transport.opacity) * Tokens.size.taskbarSpaceS
                        }
                PillButton {
                    id: previousButton
                    iconName: "media-skip-backward-symbolic"
                    label: i18nc("@action:button", "Previous")
                    onActivated: MediaPlayer.previous()
                }
                PillButton {
                    id: playButton
                    filled: true
                    tint: face.pill ? face.pill.mediaAccent : Tokens.color.accent
                    iconName: MediaPlayer.playing ? "media-playback-pause-symbolic" : "media-playback-start-symbolic"
                    label: MediaPlayer.playing ? i18nc("@action:button", "Pause") : i18nc("@action:button", "Play")
                    onActivated: MediaPlayer.playPause()
                }
                PillButton {
                    id: nextButton
                    iconName: "media-skip-forward-symbolic"
                    label: i18nc("@action:button", "Next")
                    onActivated: MediaPlayer.next()
                }
                    }
                }
            }
        }

        // The battery of the Bluetooth device that connected.
        Row {
            visible: face.kind === "bluetooth" && face.figure.length > 0
            anchors.verticalCenter: parent.verticalCenter
            spacing: Tokens.size.taskbarSpaceXs
            BatteryGlyph {
                anchors.verticalCenter: parent.verticalCenter
                percent: Math.max(0, face.pill ? face.pill.deviceLevel : 0)
                charging: false
                pluggedIn: false
                color: Tokens.color.text
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: face.figure
                textFormat: Text.PlainText
                color: Tokens.color.textSecondary
                font.family: Tokens.font.data
                font.pixelSize: Tokens.size.taskbarTextSmall
                font.features: Tokens.font.tabular
            }
        }

        // The figure: the time left, the share done, the length.
        RollingText {
            visible: face.figure.length > 0 && face.kind !== "bluetooth"
            anchors.verticalCenter: parent.verticalCenter
            text: face.figure
            widest: face.widest
            animate: face.live && face.current && !face.level
            // A time is the large figure of the pill.
            pixelSize: ["timer", "focus", "stopwatch", "call", "recording"].indexOf(face.kind) >= 0 ? Tokens.size.taskbarTextFigure : Tokens.size.taskbarText
        }

        // The main action, in the pill itself.
        PillButton {
            id: action
            visible: face.actionIcon.length > 0 && face.current
            anchors.verticalCenter: parent.verticalCenter
            iconName: face.actionIcon
            label: face.pill && face.actionIcon.length > 0 ? face.pill.actionLabelOf(face.key) : ""
            filled: face.stops
            tint: Tokens.color.destructive
            iconSize: Math.round(width * 0.5)
            onActivated: face.pill.runAction(face.key)
        }
    }
}
