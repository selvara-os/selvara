// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts

import org.kde.kirigami as Kirigami

import org.@DISTRO_ID@.design

import WelcomePrivate

// "What's new": shown once at the first login after an update that changes
// the version, and from Settings > Software Update at any time. Full screen,
// a Glass panel with the version, a "New" section of feature cards and a
// short "Fixed" list. The panel scrolls when the notes are long; Continue
// and Esc close it.
QQC2.ApplicationWindow {
    id: window

    LayoutMirroring.enabled: Qt.application.layoutDirection === Qt.RightToLeft
    LayoutMirroring.childrenInherit: true

    visibility: Window.FullScreen
    visible: true
    title: News.title
    color: Tokens.color.background

    Accessible.role: Accessible.Window
    Accessible.name: News.title

    // What the glass blurs: the accent over the plain background.
    Item {
        id: scene
        anchors.fill: parent

        Rectangle {
            anchors.fill: parent
            gradient: Gradient {
                GradientStop { position: 0.0; color: Qt.tint(Tokens.color.background, Qt.alpha(Tokens.color.accent, 0.35)) }
                GradientStop { position: 1.0; color: Tokens.color.background }
            }
        }
    }

    Shortcut {
        sequences: [StandardKey.Cancel]
        onActivated: window.close()
    }

    Item {
        id: stage
        anchors.fill: parent
        // The panel comes in with a small rise and a fade; at Minimal at once.
        opacity: Tokens.motion.enabled ? 0 : 1
        scale: Tokens.motion.enabled ? 0.97 : 1
        Component.onCompleted: {
            opacity = 1;
            scale = 1;
        }
        Behavior on opacity {
            NumberAnimation { duration: Tokens.motion.slow; easing.type: Tokens.motion.easing }
        }
        Behavior on scale {
            NumberAnimation { duration: Tokens.motion.slow; easing.type: Tokens.motion.easing }
        }

        Glass {
            id: panel
            anchors.centerIn: parent
            width: Math.min(parent.width - 2 * Tokens.spacing.xxl, 880)
            height: Math.min(parent.height - 2 * Tokens.spacing.xxl, 720)
            backdrop: scene

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: Tokens.spacing.xxl
                spacing: Tokens.spacing.l

                // Version title and date.
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: Tokens.spacing.xs

                    QQC2.Label {
                        Layout.fillWidth: true
                        text: News.title
                        wrapMode: Text.WordWrap
                        color: Tokens.color.text
                        font.family: Tokens.font.displayFamily
                        font.pixelSize: Tokens.font.largeTitle
                        font.weight: Tokens.font.bold
                        Accessible.role: Accessible.Heading
                        Accessible.name: text
                    }
                    QQC2.Label {
                        Layout.fillWidth: true
                        visible: text.length > 0
                        text: News.date
                        color: Tokens.color.textSecondary
                        font.family: Tokens.font.family
                        font.pixelSize: Tokens.font.body
                    }
                }

                QQC2.ScrollView {
                    id: scroll
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    contentWidth: availableWidth
                    // Reachable from the keyboard: Tab, then the arrows.
                    focusPolicy: Qt.StrongFocus
                    activeFocusOnTab: true
                    Accessible.role: Accessible.Pane
                    Accessible.name: i18nc("@info accessible name", "Release notes, scrollable list")
                    Keys.onUpPressed: flick.contentY = Math.max(0, flick.contentY - 60)
                    Keys.onDownPressed: flick.contentY = Math.min(Math.max(0, flick.contentHeight - flick.height), flick.contentY + 60)

                    readonly property Flickable flick: contentItem

                    ColumnLayout {
                        width: scroll.availableWidth
                        spacing: Tokens.spacing.xl

                        QQC2.Label {
                            Layout.fillWidth: true
                            visible: text.length > 0
                            text: News.summary
                            wrapMode: Text.WordWrap
                            color: Tokens.color.text
                            font.family: Tokens.font.family
                            font.pixelSize: Tokens.font.headline
                        }

                        // New.
                        QQC2.Label {
                            text: i18nc("@title section of the release notes", "New")
                            color: Tokens.color.text
                            font.family: Tokens.font.displayFamily
                            font.pixelSize: Tokens.font.headline
                            font.weight: Tokens.font.semibold
                            Accessible.role: Accessible.Heading
                            Accessible.name: text
                        }
                        GridLayout {
                            Layout.fillWidth: true
                            columns: panel.width > 700 ? 2 : 1
                            columnSpacing: Tokens.spacing.m
                            rowSpacing: Tokens.spacing.m

                            Repeater {
                                model: News.cards
                                delegate: Rectangle {
                                    id: card
                                    required property var modelData
                                    required property int index
                                    Layout.fillWidth: true
                                    Layout.preferredWidth: 1
                                    // The two cards of a row are as tall as the taller one and
                                    // start at the same line (the grid centred the shorter one,
                                    // which left the right column staggered).
                                    Layout.fillHeight: true
                                    Layout.alignment: Qt.AlignTop
                                    implicitHeight: row.implicitHeight + 2 * Tokens.spacing.m
                                    radius: Tokens.radius.l
                                    color: Tokens.color.control
                                    border.width: 1
                                    border.color: Tokens.color.border

                                    Accessible.role: Accessible.StaticText
                                    Accessible.name: modelData.title
                                    Accessible.description: modelData.text

                                    RowLayout {
                                        id: row
                                        anchors.fill: parent
                                        anchors.margins: Tokens.spacing.m
                                        spacing: Tokens.spacing.m

                                        Kirigami.Icon {
                                            Layout.alignment: Qt.AlignTop
                                            implicitWidth: 40
                                            implicitHeight: 40
                                            source: card.modelData.icon
                                            fallback: "applications-other"
                                        }
                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            Layout.alignment: Qt.AlignTop
                                            spacing: Tokens.spacing.xxs

                                            QQC2.Label {
                                                Layout.fillWidth: true
                                                text: card.modelData.title
                                                wrapMode: Text.WordWrap
                                                color: Tokens.color.text
                                                font.family: Tokens.font.family
                                                font.pixelSize: Tokens.font.body
                                                font.weight: Tokens.font.semibold
                                            }
                                            QQC2.Label {
                                                Layout.fillWidth: true
                                                text: card.modelData.text
                                                wrapMode: Text.WordWrap
                                                color: Tokens.color.textSecondary
                                                font.family: Tokens.font.family
                                                font.pixelSize: Tokens.font.body
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // Fixed.
                        QQC2.Label {
                            visible: News.fixed.length > 0
                            text: i18nc("@title section of the release notes", "Fixed")
                            color: Tokens.color.text
                            font.family: Tokens.font.displayFamily
                            font.pixelSize: Tokens.font.headline
                            font.weight: Tokens.font.semibold
                            Accessible.role: Accessible.Heading
                            Accessible.name: text
                        }
                        Repeater {
                            model: News.fixed
                            delegate: ColumnLayout {
                                id: fixedGroup
                                required property var modelData
                                Layout.fillWidth: true
                                spacing: Tokens.spacing.xs

                                QQC2.Label {
                                    Layout.fillWidth: true
                                    text: fixedGroup.modelData.group
                                    color: Tokens.color.textSecondary
                                    font.family: Tokens.font.family
                                    font.pixelSize: Tokens.font.caption
                                    font.weight: Tokens.font.semibold
                                    Accessible.role: Accessible.Heading
                                    Accessible.name: text
                                }
                                Repeater {
                                    model: fixedGroup.modelData.items
                                    delegate: RowLayout {
                                        id: fixedItem
                                        required property string modelData
                                        Layout.fillWidth: true
                                        spacing: Tokens.spacing.s

                                        Rectangle {
                                            Layout.alignment: Qt.AlignTop
                                            Layout.topMargin: 7
                                            implicitWidth: 5
                                            implicitHeight: 5
                                            radius: 3
                                            color: Tokens.color.accent
                                        }
                                        QQC2.Label {
                                            Layout.fillWidth: true
                                            text: fixedItem.modelData
                                            wrapMode: Text.WordWrap
                                            color: Tokens.color.text
                                            font.family: Tokens.font.family
                                            font.pixelSize: Tokens.font.body
                                            Accessible.role: Accessible.ListItem
                                            Accessible.name: text
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                RowLayout {
                    Layout.fillWidth: true

                    Item { Layout.fillWidth: true }
                    QQC2.Button {
                        text: i18nc("@action:button", "Continue")
                        highlighted: true
                        focus: true
                        Component.onCompleted: forceActiveFocus()
                        Keys.onReturnPressed: clicked()
                        Keys.onEnterPressed: clicked()
                        onClicked: window.close()
                    }
                }
            }
        }
    }

    onClosing: Qt.quit()
}
