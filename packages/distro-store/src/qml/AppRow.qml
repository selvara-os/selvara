// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts

import org.@DISTRO_ID@.design

import StorePrivate

// An app as a row of a list group (Updates): icon, name, what changes,
// and its action. The row opens the app's page.
QQC2.AbstractButton {
    id: row

    required property App app
    property string detail: ""

    Layout.fillWidth: true
    padding: Tokens.spacing.m
    leftPadding: Tokens.spacing.l
    rightPadding: Tokens.spacing.l
    hoverEnabled: true
    focusPolicy: Qt.StrongFocus
    Accessible.role: Accessible.ListItem
    Accessible.name: app.name

    background: Rectangle {
        color: row.hovered ? Tokens.color.control : "transparent"
        border.width: row.visualFocus ? 2 : 0
        border.color: Tokens.color.focusRing
        radius: Tokens.radius.row
    }

    contentItem: RowLayout {
        spacing: Tokens.spacing.m
        AppIcon {
            Layout.preferredWidth: Tokens.size.iconMedium
            Layout.preferredHeight: Tokens.size.iconMedium
            name: row.app.icon
        }
        ColumnLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.hair
            Text {
                Layout.fillWidth: true
                text: row.app.name
                textFormat: Text.PlainText
                wrapMode: Text.WordWrap
                color: Tokens.color.text
                font.family: Tokens.font.family
                font.pixelSize: Tokens.font.label
                font.weight: Tokens.font.medium
            }
            Text {
                Layout.fillWidth: true
                visible: text.length > 0
                text: row.app.error.length > 0 ? row.app.error : row.detail
                textFormat: Text.PlainText
                wrapMode: Text.WordWrap
                color: row.app.error.length > 0 ? Tokens.color.destructiveText : Tokens.color.textSecondary
                font.family: Tokens.font.textFamily
                font.pixelSize: Tokens.font.caption
            }
        }
        ActionButton {
            app: row.app
        }
    }
}
