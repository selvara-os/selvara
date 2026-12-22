// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Effects
import QtQuick.Layouts

import org.@DISTRO_ID@.design

import StorePrivate

// Pictures of an app, side by side. They come from the app's source on
// the internet, so they are fetched only while this page is open and the
// computer is online; offline, a line says where they would be.
ColumnLayout {
    id: shots

    property var urls: []
    readonly property bool plain: GraphicsInfo.api === GraphicsInfo.Software

    spacing: Tokens.spacing.s

    Rectangle {
        Layout.fillWidth: true
        visible: !Store.online
        implicitHeight: offline.implicitHeight + Tokens.spacing.l * 2
        radius: Tokens.radius.panel
        color: Tokens.color.surface1
        Text {
            id: offline
            anchors.fill: parent
            anchors.margins: Tokens.spacing.l
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            text: i18nc("@info", "Pictures of this app appear when this computer is connected to the internet.")
            textFormat: Text.PlainText
            wrapMode: Text.WordWrap
            color: Tokens.color.textSecondary
            font.family: Tokens.font.textFamily
            font.pixelSize: Tokens.font.body
        }
    }

    ListView {
        id: list
        Layout.fillWidth: true
        Layout.preferredHeight: 320
        visible: Store.online
        orientation: ListView.Horizontal
        spacing: Tokens.spacing.m
        clip: true
        model: Store.online ? shots.urls : []
        boundsBehavior: Flickable.StopAtBounds
        QQC2.ScrollBar.horizontal: QQC2.ScrollBar {}

        delegate: Item {
            id: shot
            required property string modelData
            height: list.height - Tokens.spacing.m
            width: image.status === Image.Ready && image.sourceSize.height > 0
                ? Math.round(height * image.sourceSize.width / image.sourceSize.height) : Math.round(height * 16 / 10)

            Rectangle {
                anchors.fill: parent
                radius: Tokens.radius.tile
                color: Tokens.color.surface1
                visible: image.status !== Image.Ready
                ProgressLine {
                    anchors.centerIn: parent
                    width: 80
                    visible: image.status === Image.Loading
                    value: Math.round(image.progress * 100)
                }
                Text {
                    anchors.centerIn: parent
                    width: parent.width - Tokens.spacing.xl * 2
                    visible: image.status === Image.Error
                    horizontalAlignment: Text.AlignHCenter
                    text: i18nc("@info", "This picture could not be loaded.")
                    textFormat: Text.PlainText
                    wrapMode: Text.WordWrap
                    color: Tokens.color.textSecondary
                    font.family: Tokens.font.textFamily
                    font.pixelSize: Tokens.font.caption
                }
            }
            Image {
                id: image
                anchors.fill: parent
                source: shot.modelData
                asynchronous: true
                fillMode: Image.PreserveAspectFit
                smooth: true
                mipmap: true
                // Without shaders (software drawing) the picture shows
                // with square corners.
                visible: shots.plain && status === Image.Ready
            }
            Rectangle {
                id: mask
                anchors.fill: parent
                radius: Tokens.radius.tile
                visible: false
                layer.enabled: true
            }
            MultiEffect {
                anchors.fill: parent
                source: image
                visible: !shots.plain && image.status === Image.Ready
                maskEnabled: true
                maskSource: mask
            }
        }
    }
}
