// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts

import org.@DISTRO_ID@.design

import StorePrivate

// An app in a grid: its icon, name, summary and where it comes from, with
// its action at the side. The whole card opens the app's page.
QQC2.AbstractButton {
    id: tile

    required property App app
    // Lines of the summary; 0 for all of it (where the grid lets each row
    // be as tall as it needs).
    property int summaryLines: 0

    implicitWidth: 300
    padding: Tokens.spacing.l
    hoverEnabled: true
    focusPolicy: Qt.StrongFocus
    Accessible.role: Accessible.Button
    Accessible.name: app.name
    Accessible.description: app.summary

    // Hover: a lighter surface and a slight lift.
    property real lift: hovered ? 1 : 0
    Spring on lift {
        preset: Motion.micro
    }
    scale: 1 + 0.015 * lift * (down ? 0 : 1)

    background: Rectangle {
        radius: Tokens.radius.panel
        color: tile.down ? Tokens.color.surface2 : Tokens.color.surface1
        border.width: tile.visualFocus ? 2 : 0
        border.color: Tokens.color.focusRing
        Rectangle {
            anchors.fill: parent
            radius: parent.radius
            color: Tokens.color.controlHover
            opacity: tile.lift
        }
    }

    contentItem: RowLayout {
        spacing: Tokens.spacing.m

        AppIcon {
            Layout.alignment: Qt.AlignTop
            Layout.preferredWidth: Tokens.size.iconLarge
            Layout.preferredHeight: Tokens.size.iconLarge
            name: tile.app.icon
        }
        ColumnLayout {
            id: texts
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignVCenter
            spacing: Tokens.spacing.hair
            Text {
                Layout.fillWidth: true
                text: tile.app.name
                textFormat: Text.PlainText
                wrapMode: Text.WordWrap
                color: Tokens.color.text
                font.family: Tokens.font.family
                font.pixelSize: Tokens.font.label
                font.weight: Tokens.font.semibold
            }
            Text {
                Layout.fillWidth: true
                visible: text.length > 0
                text: tile.app.summary
                textFormat: Text.PlainText
                wrapMode: Text.WordWrap
                maximumLineCount: tile.summaryLines > 0 ? tile.summaryLines : undefined
                elide: tile.summaryLines > 0 ? Text.ElideRight : Text.ElideNone
                color: Tokens.color.textSecondary
                font.family: Tokens.font.textFamily
                font.pixelSize: Tokens.font.caption
            }
            Text {
                Layout.fillWidth: true
                text: tile.app.sourceName
                textFormat: Text.PlainText
                wrapMode: Text.WordWrap
                color: Tokens.color.textSecondary
                font.family: Tokens.font.family
                font.pixelSize: Tokens.font.caption
                font.weight: Tokens.font.medium
            }
        }
        ActionButton {
            Layout.alignment: Qt.AlignVCenter
            app: tile.app
        }
    }
}
