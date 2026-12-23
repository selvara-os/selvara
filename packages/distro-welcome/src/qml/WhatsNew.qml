// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts

import org.@DISTRO_ID@.design

import WelcomePrivate

// "What's new": shown once at the first login after an update that changes
// the version, and from Settings > Software Update at any time. Full screen,
// one column on the plain background: the version, what is new as names with
// their explanation beside them, and a short "Fixed" list. The column scrolls when the notes are long; Continue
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

    Shortcut {
        sequences: [StandardKey.Cancel]
        onActivated: window.close()
    }

    Item {
        id: stage
        anchors.fill: parent
        // The column comes in with a small rise and a fade; at Minimal at once.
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

        Item {
            id: panel
            anchors.centerIn: parent
            width: Math.min(parent.width - 2 * Tokens.spacing.xxl, 820)
            height: Math.min(parent.height - 2 * Tokens.spacing.xxl, 860)

            ColumnLayout {
                anchors.fill: parent
                spacing: Tokens.spacing.xl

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
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: Tokens.spacing.m

                            Repeater {
                                model: News.cards
                                delegate: ColumnLayout {
                                    id: entry
                                    required property var modelData
                                    required property int index
                                    Layout.fillWidth: true
                                    spacing: Tokens.spacing.m

                                    Accessible.role: Accessible.StaticText
                                    Accessible.name: modelData.title
                                    Accessible.description: modelData.text

                                    Rectangle {
                                        Layout.fillWidth: true
                                        visible: entry.index > 0
                                        implicitHeight: 1
                                        color: Tokens.color.separator
                                    }
                                    GridLayout {
                                        Layout.fillWidth: true
                                        columns: panel.width > 600 ? 2 : 1
                                        columnSpacing: Tokens.spacing.xl
                                        rowSpacing: Tokens.spacing.xxs

                                        QQC2.Label {
                                            Layout.alignment: Qt.AlignTop
                                            Layout.preferredWidth: panel.width > 600 ? 220 : -1
                                            Layout.fillWidth: panel.width <= 600
                                            text: entry.modelData.title
                                            wrapMode: Text.WordWrap
                                            color: Tokens.color.text
                                            font.family: Tokens.font.family
                                            font.pixelSize: Tokens.font.body
                                            font.weight: Tokens.font.semibold
                                        }
                                        QQC2.Label {
                                            Layout.fillWidth: true
                                            Layout.alignment: Qt.AlignTop
                                            text: entry.modelData.text
                                            wrapMode: Text.WordWrap
                                            color: Tokens.color.textSecondary
                                            font.family: Tokens.font.family
                                            font.pixelSize: Tokens.font.body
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
                            delegate: GridLayout {
                                id: fixedGroup
                                required property var modelData
                                Layout.fillWidth: true
                                columns: panel.width > 600 ? 2 : 1
                                columnSpacing: Tokens.spacing.xl
                                rowSpacing: Tokens.spacing.xs

                                QQC2.Label {
                                    Layout.alignment: Qt.AlignTop
                                    Layout.preferredWidth: panel.width > 600 ? 220 : -1
                                    Layout.fillWidth: panel.width <= 600
                                    text: fixedGroup.modelData.group
                                    wrapMode: Text.WordWrap
                                    color: Tokens.color.text
                                    font.family: Tokens.font.family
                                    font.pixelSize: Tokens.font.body
                                    font.weight: Tokens.font.semibold
                                    Accessible.role: Accessible.Heading
                                    Accessible.name: text
                                }
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    Layout.alignment: Qt.AlignTop
                                    spacing: Tokens.spacing.xs
                                    Repeater {
                                        model: fixedGroup.modelData.items
                                        delegate: QQC2.Label {
                                            required property string modelData
                                            Layout.fillWidth: true
                                            text: modelData
                                            wrapMode: Text.WordWrap
                                            color: Tokens.color.textSecondary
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
