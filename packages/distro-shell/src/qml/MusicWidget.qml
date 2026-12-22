/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts

import org.kde.kirigami as Kirigami

import org.@DISTRO_ID@.design

import ShellPrivate

// What plays now, from the same player the Island and the Control Center
// show (MediaPlayer, through MPRIS): the cover when it is a file on this
// computer, the title, the artist and the controls.
Item {
    id: music

    // Set by the layer: this widget can be added more than once, and each
    // one offers its own menu.
    property string widgetId: ""
    property var settings: ({})
    signal settingChanged(string key, string value)

    readonly property bool active: MediaPlayer.available && MediaPlayer.loaded

    function settingsRows() { return []; }

    Accessible.role: Accessible.Grouping
    Accessible.name: active ? i18nc("@info:whatsthis accessible name, %1 title, %2 artist", "Now playing: %1, %2", MediaPlayer.title, MediaPlayer.artist)
                            : i18nc("@info:whatsthis accessible name", "Music, nothing is playing")

    // The cover as large as the card allows, the words and the controls.
    RowLayout {
        anchors.fill: parent
        anchors.margins: Tokens.spacing.m
        spacing: Tokens.spacing.m
        visible: music.active

        Rectangle {
            readonly property int side: Math.max(56, Math.min(music.height - Tokens.spacing.m * 2, Math.round(music.width * 0.36), 176))
            Layout.preferredWidth: side
            Layout.preferredHeight: side
            Layout.alignment: Qt.AlignVCenter
            radius: Tokens.radius.tile
            color: Tokens.color.control
            Image {
                id: cover
                anchors.fill: parent
                source: music.active ? MediaPlayer.artUrl : ""
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                sourceSize: Qt.size(352, 352)
                visible: status === Image.Ready
            }
            Kirigami.Icon {
                anchors.centerIn: parent
                width: Tokens.size.iconMedium
                height: width
                source: "audio-x-generic-symbolic"
                isMask: true
                color: Tokens.color.accent
                visible: cover.status !== Image.Ready
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 0

            Item {
                Layout.fillHeight: true
            }
            Text {
                Layout.fillWidth: true
                text: MediaPlayer.title || MediaPlayer.identity
                textFormat: Text.PlainText
                elide: Text.ElideRight
                wrapMode: Text.WordWrap
                maximumLineCount: music.height >= 180 ? 2 : 1
                color: Tokens.color.text
                font.family: Tokens.font.family
                font.pixelSize: Tokens.font.headline
                font.weight: Tokens.font.semibold
            }
            Text {
                Layout.fillWidth: true
                visible: text.length > 0
                text: MediaPlayer.artist
                textFormat: Text.PlainText
                elide: Text.ElideRight
                color: Tokens.color.textSecondary
                font.family: Tokens.font.textFamily
                font.pixelSize: Tokens.font.label
            }
            RowLayout {
                Layout.topMargin: Tokens.spacing.s
                spacing: Tokens.spacing.s
                ShellButton {
                    implicitWidth: implicitHeight
                    iconName: "media-skip-backward-symbolic"
                    label: i18nc("@action:button", "Previous")
                    onClicked: MediaPlayer.previous()
                }
                ShellButton {
                    implicitHeight: Tokens.spacing.xxxl
                    implicitWidth: implicitHeight
                    primary: true
                    iconName: MediaPlayer.playing ? "media-playback-pause-symbolic" : "media-playback-start-symbolic"
                    label: MediaPlayer.playing ? i18nc("@action:button", "Pause") : i18nc("@action:button", "Play")
                    onClicked: MediaPlayer.playPause()
                }
                ShellButton {
                    implicitWidth: implicitHeight
                    iconName: "media-skip-forward-symbolic"
                    label: i18nc("@action:button", "Next")
                    onClicked: MediaPlayer.next()
                }
            }
            Item {
                Layout.fillHeight: true
            }
        }
    }

    WidgetState {
        anchors.fill: parent
        visible: !music.active
        iconName: "audio-x-generic-symbolic"
        title: i18nc("@info", "Nothing is playing")
        hint: i18nc("@info", "Music and videos you play show here.")
    }
}
