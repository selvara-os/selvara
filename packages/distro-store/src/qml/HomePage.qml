// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts

import org.kde.kirigami as Kirigami

import org.@DISTRO_ID@.design

import StorePrivate

// The first page: our selection of apps, the most installed apps of
// Flathub, and the categories.
Flickable {
    id: page

    signal appClicked(App app)
    signal categoryClicked(string id, string name)

    contentWidth: width
    contentHeight: column.implicitHeight + Tokens.spacing.xxl * 2
    boundsBehavior: Flickable.StopAtBounds
    QQC2.ScrollBar.vertical: QQC2.ScrollBar {}

    readonly property int columns: Math.max(1, Math.floor(column.width / 320))

    AppList {
        id: featured
        filter: AppList.Featured
    }
    AppList {
        id: popular
        filter: AppList.Popular
        limit: page.columns * 4
    }

    ColumnLayout {
        id: column
        width: Math.min(1100, page.width - Tokens.spacing.xxl * 2)
        x: Math.round((page.width - width) / 2)
        y: Tokens.spacing.xxl
        spacing: Tokens.spacing.xl

        ColumnLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.xs
            Text {
                Layout.fillWidth: true
                text: i18nc("@title page", "Home")
                textFormat: Text.PlainText
                wrapMode: Text.WordWrap
                color: Tokens.color.text
                font.family: Tokens.font.family
                font.pixelSize: Tokens.font.largeTitle
                font.weight: Tokens.font.semibold
                Accessible.role: Accessible.Heading
                Accessible.name: text
            }
            Text {
                Layout.fillWidth: true
                text: i18nc("@info", "Apps from Flathub, Debian and @DISTRO_NAME@, all in one place.")
                textFormat: Text.PlainText
                wrapMode: Text.WordWrap
                color: Tokens.color.textSecondary
                font.family: Tokens.font.textFamily
                font.pixelSize: Tokens.font.body
            }
        }

        Repeater {
            model: Store.notices
            delegate: Notice {
                required property var modelData
                text: modelData.text
                details: modelData.details
            }
        }
        Notice {
            visible: Store.refreshing
            text: i18nc("@info", "Getting the newest list of apps…")
        }

        EmptyState {
            Layout.fillWidth: true
            Layout.topMargin: Tokens.spacing.huge
            visible: Store.loading
            busy: true
            title: i18nc("@info", "Reading the list of apps…")
        }
        EmptyState {
            Layout.fillWidth: true
            Layout.topMargin: Tokens.spacing.huge
            visible: !Store.loading && !Store.refreshing && featured.count === 0 && popular.count === 0
            icon: "system-software-install-symbolic"
            title: i18nc("@info", "No apps to show yet")
            text: Store.online ? i18nc("@info", "The list of apps could not be fetched. Open the Store again in a few minutes.")
                               : i18nc("@info", "The list of apps arrives once this computer is connected to the internet.")
        }

        SectionTitle {
            visible: featured.count > 0
            text: i18nc("@title section of the home page", "Selected apps")
        }
        GridLayout {
            Layout.fillWidth: true
            visible: featured.count > 0
            columns: page.columns
            columnSpacing: Tokens.spacing.m
            rowSpacing: Tokens.spacing.m
            Repeater {
                model: featured
                delegate: AppTile {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.preferredWidth: 1
                    onClicked: page.appClicked(app)
                }
            }
        }

        SectionTitle {
            visible: popular.count > 0
            text: i18nc("@title section of the home page", "Popular on Flathub")
        }
        GridLayout {
            Layout.fillWidth: true
            visible: popular.count > 0
            columns: page.columns
            columnSpacing: Tokens.spacing.m
            rowSpacing: Tokens.spacing.m
            Repeater {
                model: popular
                delegate: AppTile {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.preferredWidth: 1
                    onClicked: page.appClicked(app)
                }
            }
        }

        SectionTitle {
            visible: !Store.loading
            text: i18nc("@title section of the home page", "Categories")
        }
        GridLayout {
            Layout.fillWidth: true
            visible: !Store.loading
            columns: Math.max(2, page.columns + 1)
            columnSpacing: Tokens.spacing.m
            rowSpacing: Tokens.spacing.m
            Repeater {
                model: Store.categories
                delegate: QQC2.AbstractButton {
                    id: categoryButton
                    required property var modelData
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.preferredWidth: 1
                    padding: Tokens.spacing.l
                    hoverEnabled: true
                    focusPolicy: Qt.StrongFocus
                    text: modelData.name
                    Accessible.role: Accessible.Button
                    Accessible.name: text
                    onClicked: page.categoryClicked(modelData.id, modelData.name)
                    property real lift: hovered ? 1 : 0
                    Spring on lift {
                        preset: Motion.micro
                    }
                    scale: 1 + 0.015 * lift
                    background: Rectangle {
                        radius: Tokens.radius.panel
                        color: Tokens.color.surface1
                        border.width: categoryButton.visualFocus ? 2 : 0
                        border.color: Tokens.color.focusRing
                        Rectangle {
                            anchors.fill: parent
                            radius: parent.radius
                            color: Tokens.color.controlHover
                            opacity: categoryButton.lift
                        }
                    }
                    contentItem: RowLayout {
                        spacing: Tokens.spacing.m
                        Kirigami.Icon {
                            Layout.preferredWidth: Tokens.size.iconMedium
                            Layout.preferredHeight: Tokens.size.iconMedium
                            source: categoryButton.modelData.icon
                        }
                        Text {
                            Layout.fillWidth: true
                            text: categoryButton.text
                            textFormat: Text.PlainText
                            wrapMode: Text.WordWrap
                            color: Tokens.color.text
                            font.family: Tokens.font.family
                            font.pixelSize: Tokens.font.label
                            font.weight: Tokens.font.medium
                        }
                    }
                }
            }
        }
    }
}
