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

// The player's queue on the music card of the taskbar's popover (ADR-0492
// point 4): the track list, what plays marked, a track plays on a click or
// Enter. Shown only while the player has a track list (MediaQueue.available).
ColumnLayout {
    id: queue

    spacing: Tokens.spacing.s

    Text {
        Layout.fillWidth: true
        Layout.preferredHeight: 96
        visible: list.count === 0
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        wrapMode: Text.Wrap
        text: i18nc("@info the player's list of tracks is empty", "Nothing in the queue.")
        textFormat: Text.PlainText
        color: Tokens.color.textSecondary
        font.family: Tokens.font.family
        font.pixelSize: Tokens.font.footnote
    }

    ListView {
        id: list
        Layout.fillWidth: true
        Layout.preferredHeight: Math.min(contentHeight, 4 * 52)
        visible: count > 0
        clip: true
        model: MediaQueue
        currentIndex: MediaQueue.currentIndex
        keyNavigationEnabled: true
        activeFocusOnTab: true
        boundsBehavior: Flickable.StopAtBounds
        reuseItems: true
        Accessible.role: Accessible.List
        Accessible.name: i18nc("@title the player's list of tracks", "Queue")
        Component.onCompleted: positionViewAtIndex(Math.max(0, currentIndex), ListView.Center)
        QQC2.ScrollBar.vertical: QQC2.ScrollBar {}

        delegate: QQC2.ItemDelegate {
            id: row
            required property int index
            required property string title
            required property string artist
            required property url artUrl
            required property real length
            required property bool current

            width: ListView.view.width
            height: 52
            hoverEnabled: true
            highlighted: ListView.isCurrentItem && ListView.view.activeFocus
            Accessible.role: Accessible.ListItem
            Accessible.name: row.current
                ? i18nc("@info:accessibility %1 a track's title, %2 its artist", "%1, %2, playing now", row.title || i18nc("@info a track with no title", "Unknown track"), row.artist)
                : i18nc("@info:accessibility %1 a track's title, %2 its artist", "%1, %2", row.title || i18nc("@info a track with no title", "Unknown track"), row.artist)
            onClicked: MediaQueue.goTo(row.index)
            Keys.onReturnPressed: MediaQueue.goTo(row.index)
            Keys.onEnterPressed: MediaQueue.goTo(row.index)

            background: Rectangle {
                radius: Tokens.radius.m
                color: row.current ? Tokens.color.control : row.hovered || row.highlighted ? Tokens.color.controlHover : "transparent"
                border.width: row.highlighted ? 2 : 0
                border.color: Tokens.color.focusRing
            }
            contentItem: RowLayout {
                spacing: Tokens.spacing.m
                Rectangle {
                    Layout.preferredWidth: 36
                    Layout.preferredHeight: 36
                    radius: Tokens.radius.s
                    color: Tokens.color.control
                    Kirigami.ShadowedImage {
                        id: art
                        anchors.fill: parent
                        radius: parent.radius
                        asynchronous: true
                        sourceSize.width: 72
                        sourceSize.height: 72
                        source: row.artUrl
                        color: "transparent"
                        fillMode: Image.PreserveAspectCrop
                        visible: status === Image.Ready
                    }
                    Kirigami.Icon {
                        anchors.centerIn: parent
                        width: Tokens.size.iconSmall
                        height: width
                        visible: art.status !== Image.Ready
                        source: row.current ? "media-playback-start-symbolic" : "@DISTRO_ID@-queue-symbolic"
                        isMask: true
                        color: row.current ? Tokens.color.accent : Tokens.color.textSecondary
                    }
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 0
                    Text {
                        Layout.fillWidth: true
                        text: row.title || i18nc("@info a track with no title", "Unknown track")
                        elide: Text.ElideRight
                        textFormat: Text.PlainText
                        color: Tokens.color.text
                        font.family: Tokens.font.family
                        font.pixelSize: Tokens.font.footnote
                        font.weight: row.current ? Tokens.font.semibold : Tokens.font.regular
                    }
                    Text {
                        Layout.fillWidth: true
                        visible: text.length > 0
                        text: row.artist
                        elide: Text.ElideRight
                        textFormat: Text.PlainText
                        color: Tokens.color.textSecondary
                        font.family: Tokens.font.textFamily
                        font.pixelSize: Tokens.font.caption
                    }
                }
                Text {
                    visible: row.length > 0
                    text: Math.floor(row.length / 60) + ":" + (Math.round(row.length) % 60 < 10 ? "0" : "") + Math.round(row.length) % 60
                    color: Tokens.color.textSecondary
                    font.family: Tokens.font.data
                    font.pixelSize: Tokens.font.caption
                    font.features: Tokens.font.tabular
                    Accessible.ignored: true
                }
            }
        }
    }
}
