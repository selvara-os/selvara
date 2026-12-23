// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Effects
import QtQuick.Layouts

import org.kde.kirigami as Kirigami

import org.@DISTRO_ID@.design

import SettingsPrivate

// The page Settings opens with (ADR-0982): this computer, its picture and
// how full it is, light or dark, and the things people come here for, in
// their own words. Everything on it is read from this computer.
Kirigami.ScrollablePage {
    id: home

    // Opens a page by its id.
    signal opened(string id)

    padding: 0
    background: null
    globalToolBarStyle: Kirigami.ApplicationHeaderStyle.None

    property var drive: Backend.systemDrive()

    SettingsColumn {
        // This computer.
        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: Tokens.spacing.l
            Layout.rightMargin: Tokens.spacing.l
            spacing: Tokens.spacing.xl

            // Its desktop, small; a click changes the picture.
            QQC2.AbstractButton {
                id: desktop
                Layout.preferredWidth: 232
                Layout.preferredHeight: 145
                hoverEnabled: true
                focusPolicy: Qt.TabFocus
                Accessible.name: i18nc("@action:button", "Change the wallpaper")
                onClicked: home.opened("kcm_@DISTRO_ID@_wallpaper")

                contentItem: Item {
                    Kirigami.ShadowedImage {
                        anchors.fill: parent
                        radius: Tokens.radius.tile
                        source: Backend.wallpaper(Tokens.dark)
                        sourceSize: Qt.size(Math.ceil(width * Screen.devicePixelRatio * 1.2), 0)
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        color: Tokens.color.surface2
                    }
                    // The taskbar.
                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: 6
                        width: parent.width * 0.78
                        height: 11
                        radius: 4
                        color: Tokens.color.surface2
                        Row {
                            anchors.verticalCenter: parent.verticalCenter
                            x: 5
                            spacing: 3
                            Repeater {
                                model: [Tokens.accents[1], Tokens.accents[4], Tokens.accents[6], Tokens.accents[0]]
                                delegate: Rectangle {
                                    required property color modelData
                                    width: 5
                                    height: 5
                                    radius: 1.5
                                    color: modelData
                                }
                            }
                        }
                    }
                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: desktop.visualFocus ? -4 : 0
                        radius: Tokens.radius.tile + (desktop.visualFocus ? 4 : 0)
                        color: "transparent"
                        border.width: desktop.visualFocus ? 2 : 1
                        border.color: desktop.visualFocus ? Tokens.color.focusRing : Tokens.color.separator
                    }
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: Tokens.spacing.hair
                Text {
                    Layout.fillWidth: true
                    text: Backend.computerName()
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    color: Tokens.color.text
                    font.family: Tokens.font.family
                    font.pixelSize: Tokens.font.title
                    font.weight: Tokens.font.semibold
                    Accessible.role: Accessible.Heading
                    Accessible.name: text
                }
                Text {
                    Layout.fillWidth: true
                    text: "@DISTRO_NAME@ @DISTRO_VERSION_NAME@"
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    color: Tokens.color.text
                    font.family: Tokens.font.family
                    font.pixelSize: Tokens.font.body
                }
                Text {
                    Layout.fillWidth: true
                    text: Backend.computerFacts()
                    textFormat: Text.PlainText
                    wrapMode: Text.WordWrap
                    color: Tokens.color.textSecondary
                    font.family: Tokens.font.family
                    font.pixelSize: Tokens.font.caption
                }
                DriveUsageBar {
                    Layout.fillWidth: true
                    Layout.maximumWidth: 260
                    Layout.topMargin: Tokens.spacing.m
                    share: home.drive.share
                    description: home.drive.text
                }
                Text {
                    Layout.topMargin: Tokens.spacing.xs
                    text: home.drive.text
                    textFormat: Text.PlainText
                    color: Tokens.color.textSecondary
                    font.family: Tokens.font.family
                    font.pixelSize: Tokens.font.caption
                }
            }
        }

        SettingsGroup {
            SettingsRow {
                text: i18nc("@label", "Light or dark")
                SegmentedControl {
                    accessibleName: i18nc("@label", "Light or dark")
                    model: [i18nc("@option:radio color scheme", "Light"), i18nc("@option:radio color scheme", "Dark")]
                    currentIndex: Appearance.darkTheme ? 1 : 0
                    onActivated: index => Appearance.setDarkTheme(index === 1)
                }
            }
            SettingsRow {
                text: i18nc("@label", "Software updates")
                description: i18nc("@info", "Nothing restarts while you work.")
                QQC2.Button {
                    text: i18nc("@action:button opens Software Update", "See Updates")
                    onClicked: home.opened("kcm_@DISTRO_ID@_updates")
                }
            }
        }

        // What people come here for, as they would say it.
        SettingsGroup {
            title: i18nc("@title:group on the first page of Settings", "I want to…")

            GridLayout {
                Layout.fillWidth: true
                Layout.leftMargin: Tokens.spacing.s
                Layout.rightMargin: Tokens.spacing.s
                columns: 2
                columnSpacing: Tokens.spacing.s
                rowSpacing: Tokens.spacing.hair
                uniformCellWidths: true

                Repeater {
                    model: [
                        { page: "kcm_networkmanagement", picture: "network", text: i18nc("@action a task on the first page of Settings", "Connect to a Wi-Fi network") },
                        { page: "kcm_bluetooth", picture: "network", text: i18nc("@action a task on the first page of Settings", "Connect headphones or a mouse") },
                        { page: "kcm_@DISTRO_ID@_displays", picture: "displays", text: i18nc("@action a task on the first page of Settings", "Make text and icons larger") },
                        { page: "kcm_pulseaudio", picture: "displays", text: i18nc("@action a task on the first page of Settings", "Choose where sound plays") },
                        { page: "kcm_@DISTRO_ID@_taskbar", picture: "desktop", text: i18nc("@action a task on the first page of Settings", "Move or resize the taskbar") },
                        { page: "kcm_@DISTRO_ID@_appearance", picture: "appearance", text: i18nc("@action a task on the first page of Settings", "Change the accent color") },
                        { page: "kcm_componentchooser", picture: "apps", text: i18nc("@action a task on the first page of Settings", "Choose my browser and mail app") },
                        { page: "kcm_keyboard", picture: "keyboard", text: i18nc("@action a task on the first page of Settings", "Add a keyboard layout") },
                        { page: "kcm_@DISTRO_ID@_users", picture: "privacy", text: i18nc("@action a task on the first page of Settings", "Change my password") },
                        { page: "kcm_@DISTRO_ID@_storage", picture: "system", text: i18nc("@action a task on the first page of Settings", "Free up space") }
                    ]
                    delegate: QQC2.AbstractButton {
                        id: task
                        required property var modelData
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        implicitHeight: Math.max(Tokens.spacing.rowLarge, implicitContentHeight + Tokens.spacing.s * 2)
                        leftPadding: Tokens.spacing.s
                        rightPadding: Tokens.spacing.s
                        hoverEnabled: true
                        focusPolicy: Qt.TabFocus
                        text: modelData.text
                        Accessible.name: text
                        onClicked: home.opened(modelData.page)
                        background: Rectangle {
                            radius: Tokens.radius.control
                            color: task.hovered || task.down ? Tokens.color.control : "transparent"
                            border.width: task.visualFocus ? 2 : 0
                            border.color: Tokens.color.focusRing
                        }
                        contentItem: RowLayout {
                            spacing: Tokens.spacing.m
                            Image {
                                source: Qt.resolvedUrl("../icons/" + task.modelData.picture + ".svg")
                                sourceSize: Qt.size(24, 24)
                                Layout.preferredWidth: 24
                                Layout.preferredHeight: 24
                            }
                            Text {
                                Layout.fillWidth: true
                                text: task.text
                                textFormat: Text.PlainText
                                wrapMode: Text.WordWrap
                                color: Tokens.color.text
                                font.family: Tokens.font.family
                                font.pixelSize: Tokens.font.body
                            }
                        }
                    }
                }
            }
        }
    }
}
