// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts

import org.kde.kirigami as Kirigami

import org.@DISTRO_ID@.design

import AppChooserPrivate

// "Open with": the question of the desktop portal, in our look. The apps
// made for the kind of file come first, then the others; a search field
// finds one by name; the choice can be kept for this kind of file.
QQC2.ApplicationWindow {
    id: window

    property string query: ""
    readonly property var shown: {
        const text = window.query.trim().toLowerCase();
        const list = [];
        for (const app of Chooser.apps) {
            if (text.length === 0 || app.name.toLowerCase().indexOf(text) >= 0)
                list.push(app);
        }
        return list;
    }

    width: 460
    height: 580
    minimumWidth: 380
    minimumHeight: 420
    flags: Qt.Dialog
    title: i18nc("@title:window", "Open With")
    color: Kirigami.Theme.backgroundColor

    function open(index) {
        if (index >= 0 && index < window.shown.length)
            Chooser.choose(window.shown[index].id, always.checked);
    }

    Shortcut {
        sequence: "Escape"
        onActivated: Chooser.cancel()
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: Tokens.spacing.xl
        spacing: Tokens.spacing.m

        QQC2.Label {
            Layout.fillWidth: true
            text: Chooser.subject.length > 0 ? i18nc("@title %1 is a file name or a link", "Open %1 with", Chooser.subject) : i18nc("@title", "Open with")
            elide: Text.ElideMiddle
            color: Tokens.color.text
            font.family: Tokens.font.displayFamily
            font.pixelSize: Tokens.font.title
            font.weight: Tokens.font.semibold
            Accessible.role: Accessible.Heading
        }

        QQC2.TextField {
            id: search
            Layout.fillWidth: true
            placeholderText: i18nc("@info:placeholder", "Search apps")
            text: window.query
            onTextChanged: window.query = text
            Accessible.name: i18nc("@label accessible name", "Search apps")
            Keys.onDownPressed: list.forceActiveFocus()
            Keys.onReturnPressed: window.open(list.currentIndex)
            Component.onCompleted: forceActiveFocus()
        }

        QQC2.ScrollView {
            Layout.fillWidth: true
            Layout.fillHeight: true

            ListView {
                id: list
                clip: true
                model: window.shown
                currentIndex: 0
                keyNavigationEnabled: true
                highlightFollowsCurrentItem: true
                Accessible.role: Accessible.List
                Accessible.name: i18nc("@label accessible name", "Applications")

                // The preselected app is the first one selected.
                onModelChanged: {
                    let index = 0;
                    for (let i = 0; i < window.shown.length; ++i) {
                        if (window.shown[i].id === Chooser.preselected) {
                            index = i;
                            break;
                        }
                    }
                    currentIndex = index;
                }

                section.property: "group"
                section.delegate: QQC2.Label {
                    required property string section
                    width: ListView.view.width
                    topPadding: Tokens.spacing.m
                    bottomPadding: Tokens.spacing.xs
                    text: section === "recommended" ? i18nc("@title:group", "Recommended") : i18nc("@title:group", "Other apps")
                    color: Tokens.color.textSecondary
                    font.family: Tokens.font.family
                    font.pixelSize: Tokens.font.caption
                    font.weight: Tokens.font.semibold
                }

                delegate: QQC2.ItemDelegate {
                    id: row
                    required property var modelData
                    required property int index
                    width: ListView.view.width
                    highlighted: ListView.isCurrentItem
                    text: modelData.name
                    icon.name: modelData.icon
                    icon.width: 24
                    icon.height: 24
                    font.family: Tokens.font.family
                    font.pixelSize: Tokens.font.label
                    Accessible.name: modelData.name
                    onClicked: list.currentIndex = index
                    onDoubleClicked: window.open(index)
                    Keys.onReturnPressed: window.open(index)
                    Keys.onEnterPressed: window.open(index)
                }

                QQC2.Label {
                    anchors.centerIn: parent
                    visible: list.count === 0
                    text: i18nc("@info", "No app found")
                    color: Tokens.color.textSecondary
                }
            }
        }

        QQC2.CheckBox {
            id: always
            Layout.fillWidth: true
            text: Chooser.alwaysLabel
            Accessible.name: Chooser.alwaysLabel
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.s
            Item {
                Layout.fillWidth: true
            }
            QQC2.Button {
                text: i18nc("@action:button", "Cancel")
                onClicked: Chooser.cancel()
            }
            QQC2.Button {
                text: i18nc("@action:button", "Open")
                highlighted: true
                enabled: list.count > 0
                onClicked: window.open(list.currentIndex)
            }
        }
    }
}
