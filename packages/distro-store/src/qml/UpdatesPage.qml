// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts

import org.@DISTRO_ID@.design

import StorePrivate

// Every update in one place (ADR-0375): apps from Flathub, which update
// at once and take the new version the next time they open, and the
// system with the apps installed with it.
Flickable {
    id: page

    signal appClicked(App app)

    contentWidth: width
    contentHeight: column.implicitHeight + Tokens.spacing.xxl * 2
    boundsBehavior: Flickable.StopAtBounds
    QQC2.ScrollBar.vertical: QQC2.ScrollBar {}

    AppList {
        id: apps
        filter: AppList.Updates
    }

    readonly property bool nothing: apps.count === 0 && Store.sharedUpdateCount === 0

    ColumnLayout {
        id: column
        width: Math.min(820, page.width - Tokens.spacing.xxl * 2)
        x: Math.round((page.width - width) / 2)
        y: Tokens.spacing.xxl
        spacing: Tokens.spacing.xl

        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.m
            Text {
                Layout.fillWidth: true
                text: i18nc("@title page", "Updates")
                textFormat: Text.PlainText
                wrapMode: Text.WordWrap
                color: Tokens.color.text
                font.family: Tokens.font.family
                font.pixelSize: Tokens.font.largeTitle
                font.weight: Tokens.font.semibold
                Accessible.role: Accessible.Heading
                Accessible.name: text
            }
            QQC2.Button {
                text: i18nc("@action:button look for updates again", "Check again")
                enabled: !Store.checkingUpdates && !Store.updatingAll
                onClicked: Store.checkUpdates()
            }
        }

        Notice {
            visible: Store.updatesDone.length > 0
            text: Store.updatesDone
        }
        Notice {
            visible: Store.updatesError.length > 0
            warning: true
            text: Store.updatesError
            details: Store.updatesErrorDetails
        }

        EmptyState {
            Layout.fillWidth: true
            Layout.topMargin: Tokens.spacing.huge
            visible: Store.checkingUpdates && page.nothing
            busy: true
            title: i18nc("@info", "Looking for updates…")
        }
        EmptyState {
            Layout.fillWidth: true
            Layout.topMargin: Tokens.spacing.huge
            visible: !Store.checkingUpdates && page.nothing && Store.updatesError.length === 0
            icon: "emblem-default-symbolic"
            title: i18nc("@info", "Everything is up to date")
            text: i18nc("@info", "The Store looks for updates each time it opens.")
        }

        // Apps from Flathub.
        ColumnLayout {
            Layout.fillWidth: true
            visible: apps.count > 0 || Store.sharedUpdateCount > 0
            spacing: Tokens.spacing.s

            RowLayout {
                Layout.fillWidth: true
                spacing: Tokens.spacing.m
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: Tokens.spacing.hair
                    SectionTitle {
                        text: i18nc("@title section of the updates page", "Apps")
                    }
                    Text {
                        Layout.fillWidth: true
                        text: i18nc("@info", "No restart needed: an open app takes the new version the next time it opens.")
                        textFormat: Text.PlainText
                        wrapMode: Text.WordWrap
                        color: Tokens.color.textSecondary
                        font.family: Tokens.font.textFamily
                        font.pixelSize: Tokens.font.caption
                    }
                }
                QQC2.Button {
                    text: i18nc("@action:button", "Update All")
                    highlighted: true
                    enabled: !Store.updatingAll
                    onClicked: Store.updateAll()
                }
            }

            Rectangle {
                Layout.fillWidth: true
                implicitHeight: appRows.implicitHeight + Tokens.spacing.s * 2
                radius: Tokens.radius.panel
                color: Tokens.color.surface1
                ColumnLayout {
                    id: appRows
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: Tokens.spacing.s
                    spacing: 0
                    Repeater {
                        model: apps
                        delegate: AppRow {
                            detail: app.newVersion.length > 0 ? i18nc("@info, %1 a version", "Version %1", app.newVersion) : app.sourceName
                            onClicked: page.appClicked(app)
                        }
                    }
                    // The parts that several apps share.
                    RowLayout {
                        Layout.fillWidth: true
                        Layout.margins: Tokens.spacing.m
                        Layout.leftMargin: Tokens.spacing.l
                        visible: Store.sharedUpdateCount > 0
                        spacing: Tokens.spacing.m
                        Text {
                            Layout.fillWidth: true
                            text: i18ncp("@info", "One update of parts that apps share", "%1 updates of parts that apps share", Store.sharedUpdateCount)
                            textFormat: Text.PlainText
                            wrapMode: Text.WordWrap
                            color: Tokens.color.text
                            font.family: Tokens.font.family
                            font.pixelSize: Tokens.font.label
                            font.weight: Tokens.font.medium
                        }
                        ProgressLine {
                            Layout.preferredWidth: 96
                            visible: Store.updatingAll
                            value: -1
                        }
                    }
                }
            }
        }
    }
}
