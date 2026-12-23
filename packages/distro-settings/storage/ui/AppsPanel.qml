// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.@DISTRO_ID@.design

// Settings > Storage > Apps: every app on this computer, the largest first,
// with what it takes and the two things that can be done with it. Removing an
// app and clearing a cache are asked for once, with the app and its size
// named, and only ever touch the app's own files.
Kirigami.Dialog {
    id: panel

    readonly property string domain: "kcm_@DISTRO_ID@_storage"
    // What the search leaves, in the order of the list: the largest first.
    readonly property var shown: kcm.apps.filter(app => kcm.matchesQuery(app, search.text))
    // Not an int: the apps of a computer pass 2 GB, and an int turns negative.
    readonly property real shownBytes: shown.reduce((sum, app) => sum + app.total, 0)
    // The largest app, which the bars of the others are measured against.
    readonly property real largestBytes: kcm.apps.reduce((most, app) => Math.max(most, app.total), 1)

    // "12 apps, 4.1 GB", for the apps the search leaves and for the page.
    function summary(count, bytes) {
        const size = kcm.formatSize(bytes);
        return count === 1 ? i18ndc(panel.domain, "@info one app and the size of it", "1 app, %1", size)
                           : i18ndc(panel.domain, "@info %1 is the number of apps, %2 their total size", "%1 apps, %2", count, size);
    }

    title: i18ndc(panel.domain, "@title:window", "Apps")
    preferredWidth: Kirigami.Units.gridUnit * 44
    preferredHeight: Kirigami.Units.gridUnit * 34
    standardButtons: Kirigami.Dialog.Close
    padding: Tokens.spacing.l
    onOpened: {
        // What an earlier action said belongs to the page, not to this list.
        kcm.clearMessage();
        search.forceActiveFocus();
    }

    ColumnLayout {
        spacing: Tokens.spacing.m

        SearchField {
            id: search
            Layout.fillWidth: true
            placeholderText: i18ndc(panel.domain, "@info:placeholder", "Search apps")
            Accessible.name: i18ndc(panel.domain, "@label accessible name", "Search apps")
            Keys.onDownPressed: list.forceActiveFocus()
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.m
            Text {
                Layout.fillWidth: true
                text: panel.summary(panel.shown.length, panel.shownBytes)
                textFormat: Text.PlainText
                elide: Text.ElideRight
                color: Tokens.color.text
                font.family: Tokens.font.textFamily
                font.pixelSize: Tokens.font.label
                Accessible.role: Accessible.StaticText
                Accessible.name: text
            }
            QQC2.BusyIndicator {
                visible: kcm.appsLoading
                running: visible
                implicitWidth: Kirigami.Units.iconSizes.small
                implicitHeight: implicitWidth
                Accessible.name: i18ndc(panel.domain, "@info:progress", "Listing apps")
            }
        }

        // The result of the last action, or what went wrong, in place.
        Text {
            Layout.fillWidth: true
            visible: kcm.message.length > 0
            text: kcm.message
            textFormat: Text.PlainText
            wrapMode: Text.WordWrap
            color: kcm.messageIsError ? Tokens.color.destructiveText : Tokens.color.textSecondary
            font.family: Tokens.font.textFamily
            font.pixelSize: Tokens.font.caption
            Accessible.role: Accessible.StaticText
            Accessible.name: text
        }

        ListView {
            id: list
            Layout.fillWidth: true
            Layout.fillHeight: true
            // A list has no height of its own: without this the dialog gave
            // it none, and the apps were counted but not shown.
            Layout.preferredHeight: Kirigami.Units.gridUnit * 22
            clip: true
            spacing: Tokens.spacing.xs
            boundsBehavior: Flickable.StopAtBounds
            keyNavigationEnabled: true
            model: panel.shown
            Accessible.role: Accessible.List
            Accessible.name: i18ndc(panel.domain, "@info accessible name", "Apps, the largest first")
            QQC2.ScrollBar.vertical: QQC2.ScrollBar {}

            delegate: QQC2.ItemDelegate {
                id: appRow

                required property var modelData
                readonly property bool busyHere: kcm.busyId === modelData.key
                readonly property bool blockedUninstall: modelData.uninstallBlocked.length > 0
                readonly property bool canClear: modelData.canClearCache && kcm.busyId === ""

                width: ListView.view.width
                hoverEnabled: true
                padding: Tokens.spacing.m
                background: Rectangle {
                    radius: Tokens.radius.menu
                    color: Qt.alpha(Tokens.color.text, appRow.hovered || appRow.activeFocus ? 0.08 : 0.04)
                    border.width: appRow.visualFocus ? 2 : 0
                    border.color: Tokens.color.accent
                }
                Accessible.role: Accessible.ListItem
                Accessible.name: i18ndc(panel.domain, "@info accessible row of an app: its name, its kind, its size", "%1, %2, %3",
                                        appRow.modelData.name, appRow.modelData.kindText, appRow.modelData.totalText)
                Accessible.description: appRow.modelData.detail

                contentItem: RowLayout {
                    spacing: Tokens.spacing.m

                    Kirigami.Icon {
                        Layout.preferredWidth: Tokens.size.iconMedium
                        Layout.preferredHeight: Tokens.size.iconMedium
                        source: appRow.modelData.icon
                        fallback: "application-x-executable"
                        Accessible.ignored: true
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: Tokens.spacing.hair
                        Text {
                            Layout.fillWidth: true
                            text: appRow.modelData.name
                            textFormat: Text.PlainText
                            elide: Text.ElideRight
                            color: Tokens.color.text
                            font.family: Tokens.font.family
                            font.pixelSize: Tokens.font.label
                            font.weight: Tokens.font.medium
                            Accessible.ignored: true
                        }
                        Text {
                            Layout.fillWidth: true
                            text: appRow.modelData.kindText + " · " + appRow.modelData.detail
                            textFormat: Text.PlainText
                            elide: Text.ElideRight
                            color: Tokens.color.textSecondary
                            font.family: Tokens.font.textFamily
                            font.pixelSize: Tokens.font.caption
                            Accessible.ignored: true
                        }
                        // How much of the largest app this one takes.
                        Rectangle {
                            Layout.fillWidth: true
                            Layout.topMargin: Tokens.spacing.xs
                            implicitHeight: Tokens.spacing.xs
                            radius: height / 2
                            color: Qt.alpha(Tokens.color.text, 0.1)
                            Rectangle {
                                width: Math.max(height, parent.width * appRow.modelData.total / panel.largestBytes)
                                height: parent.height
                                radius: height / 2
                                color: Tokens.color.accent
                            }
                        }
                    }
                    QQC2.BusyIndicator {
                        visible: appRow.busyHere
                        running: visible
                        implicitWidth: Kirigami.Units.iconSizes.small
                        implicitHeight: implicitWidth
                        Accessible.name: i18ndc(panel.domain, "@info:progress", "Working")
                    }
                    Text {
                        Layout.preferredWidth: 96
                        text: appRow.modelData.totalText
                        textFormat: Text.PlainText
                        horizontalAlignment: Text.AlignRight
                        color: Tokens.color.text
                        font.family: Tokens.font.family
                        font.pixelSize: Tokens.font.label
                        Accessible.ignored: true
                    }
                    QQC2.Button {
                        flat: true
                        enabled: appRow.canClear
                        text: i18ndc(panel.domain, "@action:button", "Clear cache")
                        Accessible.name: i18ndc(panel.domain, "@action accessible name %1 is an app name", "Clear the cache of %1", appRow.modelData.name)
                        Accessible.description: appRow.modelData.cacheBlocked
                        QQC2.ToolTip.visible: hovered && !enabled && appRow.modelData.cacheBlocked.length > 0
                        QQC2.ToolTip.text: appRow.modelData.cacheBlocked
                        onClicked: confirm.openFor(appRow.modelData, "cache")
                    }
                    QQC2.Button {
                        enabled: !appRow.blockedUninstall && kcm.busyId === ""
                        text: i18ndc(panel.domain, "@action:button", "Uninstall")
                        Accessible.name: i18ndc(panel.domain, "@action accessible name %1 is an app name", "Uninstall %1", appRow.modelData.name)
                        Accessible.description: appRow.modelData.uninstallBlocked
                        QQC2.ToolTip.visible: hovered && !enabled && appRow.modelData.uninstallBlocked.length > 0
                        QQC2.ToolTip.text: appRow.modelData.uninstallBlocked
                        onClicked: confirm.openFor(appRow.modelData, "uninstall")
                    }
                }
            }

            Text {
                anchors.centerIn: parent
                width: parent.width - Tokens.spacing.l * 2
                visible: list.count === 0
                text: kcm.apps.length === 0 && kcm.appsLoading ? i18ndc(panel.domain, "@info", "Reading the apps…")
                                                              : i18ndc(panel.domain, "@info", "No app matches the search.")
                textFormat: Text.PlainText
                wrapMode: Text.WordWrap
                horizontalAlignment: Text.AlignHCenter
                color: Tokens.color.textSecondary
                font.family: Tokens.font.textFamily
                font.pixelSize: Tokens.font.body
                Accessible.role: Accessible.StaticText
                Accessible.name: text
            }
        }
    }

    // One question before anything is removed, naming the app and its size.
    Kirigami.Dialog {
        id: confirm

        property var target: ({})
        property string action: "uninstall"

        function openFor(app, action) {
            confirm.target = app;
            confirm.action = action;
            confirm.open();
        }

        title: confirm.action === "uninstall"
               ? i18ndc(panel.domain, "@title:window %1 is an app name", "Uninstall %1?", confirm.target.name === undefined ? "" : confirm.target.name)
               : i18ndc(panel.domain, "@title:window %1 is an app name", "Clear the cache of %1?", confirm.target.name === undefined ? "" : confirm.target.name)
        preferredWidth: Kirigami.Units.gridUnit * 26
        standardButtons: Kirigami.Dialog.NoButton
        customFooterActions: [
            Kirigami.Action {
                text: confirm.action === "uninstall" ? i18ndc(panel.domain, "@action:button", "Uninstall")
                                                     : i18ndc(panel.domain, "@action:button", "Clear cache")
                icon.name: "edit-delete"
                onTriggered: {
                    const key = confirm.target.key;
                    const action = confirm.action;
                    confirm.close();
                    if (action === "uninstall")
                        kcm.uninstall(key);
                    else
                        kcm.clearCache(key);
                }
            },
            Kirigami.Action {
                text: i18ndc(panel.domain, "@action:button", "Cancel")
                icon.name: "dialog-cancel"
                onTriggered: confirm.close()
            }
        ]

        ColumnLayout {
            spacing: Tokens.spacing.s
            Text {
                Layout.fillWidth: true
                text: {
                    const app = confirm.target;
                    if (confirm.action === "cache") {
                        if (!(app.cacheSize > 0))
                            return i18ndc(panel.domain, "@info", "Its cache is empty right now. The folders below will be emptied.");
                        return i18ndc(panel.domain, "@info %1 is a size", "Its %1 of cache will be deleted. This cannot be undone.",
                                      app.cacheText === undefined ? "" : app.cacheText);
                    }
                    if (app.kind === "appimage" || app.kind === "archive")
                        return i18ndc(panel.domain, "@info %1 is a size", "It will be moved to the trash, where you can bring it back. Its %1 of files and settings go with it.",
                                      app.totalText === undefined ? "" : app.totalText);
                    return i18ndc(panel.domain, "@info %1 is a size", "Its %1 of data will be deleted with it. This cannot be undone.",
                                  app.totalText === undefined ? "" : app.totalText);
                }
                textFormat: Text.PlainText
                wrapMode: Text.WordWrap
                color: Tokens.color.text
                font.family: Tokens.font.textFamily
                font.pixelSize: Tokens.font.body
                Accessible.role: Accessible.StaticText
                Accessible.name: text
            }
            // The folders Clear Cache empties, and nothing else.
            Repeater {
                model: confirm.action === "cache" && confirm.target.cacheList !== undefined ? confirm.target.cacheList : []
                Text {
                    required property var modelData
                    Layout.fillWidth: true
                    text: modelData
                    textFormat: Text.PlainText
                    elide: Text.ElideMiddle
                    color: Tokens.color.textSecondary
                    font.family: Tokens.font.family
                    font.pixelSize: Tokens.font.caption
                    Accessible.ignored: true
                }
            }
        }
    }
}
