// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts

import org.kde.kirigami as Kirigami

import org.@DISTRO_ID@.design

import WelcomePrivate

// Every app of the system in one grid: its icon, its name and one line
// about it. A card opens the app.
Page {
    id: page

    readonly property var apps: [
        { id: "files", icon: "system-file-manager", name: i18nc("@title app name", "Files"),
          line: i18nc("@info app description", "Browse, preview and organize your files and drives.") },
        { id: "settings", icon: "@DISTRO_ID@-settings", name: i18nc("@title app name", "Settings"),
          line: i18nc("@info app description", "Change how the computer looks, sounds and behaves, and install updates.") },
        { id: "store", icon: "@DISTRO_ID@-store", name: i18nc("@title app name", "Store"),
          line: i18nc("@info app description", "Find, install and remove apps.") },
        { id: "preview", icon: "@DISTRO_ID@-preview", name: i18nc("@title app name", "Preview"),
          line: i18nc("@info app description", "Look at pictures and PDFs, sign and annotate them.") },
        { id: "text-editor", icon: "@DISTRO_ID@-text-editor", name: i18nc("@title app name", "Text Editor"),
          line: i18nc("@info app description", "Write notes and text, saved as you type.") },
        { id: "screenshot", icon: "spectacle", name: i18nc("@title app name", "Screenshot"),
          line: i18nc("@info app description", "Capture the screen or record it.") },
        { id: "rings", icon: "@DISTRO_ID@-rings", name: i18nc("@title app name", "Rings"),
          line: i18nc("@info app description", "Go back to how the system was before a change.") },
        { id: "migration", icon: "document-import", name: i18nc("@title app name", "Migration"),
          line: i18nc("@info app description", "Bring your files and settings from another system.") }
    ]

    fillBody: true

    Flickable {
        anchors.fill: parent
        anchors.topMargin: Tokens.spacing.xl * 2
        contentHeight: grid.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        GridLayout {
            id: grid
            width: parent.width
            columns: Math.max(1, Math.min(4, Math.floor(width / 230)))
            columnSpacing: Tokens.spacing.l
            rowSpacing: Tokens.spacing.l

            Repeater {
                model: page.apps
                delegate: QQC2.AbstractButton {
                    id: card
                    required property var modelData
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    Layout.fillHeight: true
                    implicitHeight: content.implicitHeight + 2 * Tokens.spacing.l
                    focusPolicy: Qt.StrongFocus
                    hoverEnabled: true
                    text: modelData.name
                    Keys.onReturnPressed: clicked()
                    Accessible.role: Accessible.Button
                    Accessible.name: modelData.name
                    Accessible.description: modelData.line
                    onClicked: Backend.openApp(modelData.id)

                    background: Rectangle {
                        radius: Tokens.radius.l
                        color: card.hovered || card.visualFocus ? Tokens.color.controlHover : Tokens.color.control
                        border.width: card.visualFocus ? 2 : 1
                        border.color: card.visualFocus ? Tokens.color.focusRing : Tokens.color.border
                    }
                    contentItem: ColumnLayout {
                        id: content
                        spacing: Tokens.spacing.s
                        Kirigami.Icon {
                            Layout.alignment: Qt.AlignHCenter
                            Layout.topMargin: Tokens.spacing.s
                            source: card.modelData.icon
                            implicitWidth: 48
                            implicitHeight: 48
                        }
                        QQC2.Label {
                            Layout.fillWidth: true
                            horizontalAlignment: Text.AlignHCenter
                            text: card.modelData.name
                            color: Tokens.color.text
                            font.family: Tokens.font.family
                            font.pixelSize: Tokens.font.body
                            font.weight: Tokens.font.semibold
                        }
                        QQC2.Label {
                            Layout.fillWidth: true
                            horizontalAlignment: Text.AlignHCenter
                            wrapMode: Text.WordWrap
                            Layout.fillHeight: true
                            verticalAlignment: Text.AlignTop
                            text: card.modelData.line
                            color: Tokens.color.textSecondary
                            font.family: Tokens.font.textFamily
                            font.pixelSize: Tokens.font.footnote
                        }
                    }
                }
            }
        }
    }
}
