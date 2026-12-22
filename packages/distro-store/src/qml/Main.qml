// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts

import org.@DISTRO_ID@.design

import StorePrivate

// @DISTRO_BRAND@ Store (ADR-0370, docs/beta1-spec.md 13.3): a glass sidebar
// with the search field, Home, Installed, Updates and the categories; the
// page beside it on an opaque ground. Typing in the field shows the
// results at once, from the first letter.
QQC2.ApplicationWindow {
    id: window

    title: i18nc("@title:window", "Store")
    width: 1120
    height: 760
    minimumWidth: 760
    minimumHeight: 520
    visible: true
    color: "transparent"
    background: null

    // "home", "installed", "updates", "category", "search".
    property string section: "home"
    property string category: ""
    property string categoryName: ""
    // The app whose page is open, over the section; null for none.
    property App currentApp: null

    function go(name) {
        if (name === "installed")
            Store.rescanLocal();
        currentApp = null;
        section = name;
        if (name !== "search" && search.text.length > 0)
            search.text = "";
    }
    function showCategory(id, name) {
        category = id;
        categoryName = name;
        go("category");
    }
    function openApp(app) {
        if (!app)
            return;
        Store.requestDetails(app);
        currentApp = app;
    }
    function back() {
        currentApp = null;
    }
    // Called by the program for "--search".
    function showSearch(text) {
        search.text = text;
    }
    // Called by the program for "--updates".
    function showUpdates() {
        go("updates");
    }

    WindowBlur {
        window: window
        area: Qt.rect(sidebar.x, sidebar.y, sidebar.width, sidebar.height)
        active: Tokens.glass.blur
    }

    Connections {
        target: Store
        function onAppRequested(app) {
            window.openApp(app);
            window.raise();
            window.requestActivate();
        }
        function onMessage(text) {
            toast.show(text);
        }
    }

    Shortcut {
        sequences: [StandardKey.Find]
        onActivated: search.forceActiveFocus()
    }
    Shortcut {
        sequences: [StandardKey.Back, "Escape"]
        enabled: window.currentApp !== null
        onActivated: window.back()
    }

    RowLayout {
        anchors.fill: parent
        spacing: 0

        // Sidebar.
        Item {
            id: sidebar
            Layout.fillHeight: true
            Layout.preferredWidth: 248

            Glass {
                anchors.fill: parent
                radius: 0
                highlight: false
                // Behind a window lie other windows, not only the wallpaper
                // (ADR-0454).
                fill: Qt.alpha(Tokens.glass.surface, Tokens.glass.opacity(Tokens.glass.windowPane))
            }
            Rectangle {
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                anchors.right: parent.right
                width: 1
                color: Tokens.color.separator
            }

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: Tokens.spacing.m
                spacing: Tokens.spacing.m

                SearchField {
                    id: search
                    objectName: "search"
                    Layout.fillWidth: true
                    focus: true
                    placeholderText: i18nc("@info:placeholder", "Search apps")
                    Accessible.name: i18nc("@info:whatsthis accessible name", "Search apps")
                    onTextChanged: {
                        if (text.trim().length > 0) {
                            window.currentApp = null;
                            window.section = "search";
                        } else if (window.section === "search") {
                            window.section = "home";
                        }
                    }
                    onAccepted: {
                        if (window.section === "search" && pages.currentItem && pages.currentItem.firstApp)
                            window.openApp(pages.currentItem.firstApp());
                    }
                    Keys.onDownPressed: if (pages.currentItem && pages.currentItem.focusFirst) pages.currentItem.focusFirst()
                }

                Flickable {
                    id: navigation
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.rightMargin: -Tokens.spacing.m
                    clip: true
                    contentWidth: width
                    contentHeight: entries.implicitHeight
                    boundsBehavior: Flickable.StopAtBounds
                    QQC2.ScrollBar.vertical: QQC2.ScrollBar {}

                    ColumnLayout {
                        id: entries
                        width: navigation.width - Tokens.spacing.m
                        spacing: Tokens.spacing.hair

                        SidebarItem {
                            text: i18nc("@title sidebar entry", "Home")
                            symbol: "go-home-symbolic"
                            current: window.section === "home"
                            onClicked: window.go("home")
                        }
                        SidebarItem {
                            text: i18nc("@title sidebar entry", "Installed")
                            symbol: "folder-download-symbolic"
                            current: window.section === "installed"
                            onClicked: window.go("installed")
                        }
                        SidebarItem {
                            text: i18nc("@title sidebar entry", "Updates")
                            symbol: "system-software-update-symbolic"
                            current: window.section === "updates"
                            badge: Store.updateCount
                            onClicked: window.go("updates")
                        }

                        Text {
                            Layout.fillWidth: true
                            Layout.topMargin: Tokens.spacing.l
                            text: i18nc("@title sidebar section", "Categories")
                            textFormat: Text.PlainText
                            wrapMode: Text.WordWrap
                            leftPadding: Tokens.spacing.s
                            bottomPadding: Tokens.spacing.xs
                            color: Tokens.color.textSecondary
                            font.family: Tokens.font.family
                            font.pixelSize: Tokens.font.caption
                            font.weight: Tokens.font.medium
                            Accessible.role: Accessible.Heading
                            Accessible.name: text
                        }
                        Repeater {
                            model: Store.categories
                            delegate: SidebarItem {
                                required property var modelData
                                text: modelData.name
                                symbol: modelData.icon
                                current: window.section === "category" && window.category === modelData.id
                                onClicked: window.showCategory(modelData.id, modelData.name)
                            }
                        }
                    }
                }
            }
        }

        // The page, on an opaque ground.
        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            color: Tokens.color.background

            PageHost {
                id: pages
                anchors.fill: parent
                pageKey: window.currentApp ? "app:" + window.currentApp.key
                       : window.section === "category" ? "category:" + window.category
                       : window.section === "search" ? "search" : window.section
                page: window.currentApp ? appPage
                    : window.section === "updates" ? updatesPage
                    : window.section === "home" ? homePage
                    : listPage
            }
        }
    }

    Component {
        id: homePage
        HomePage {
            onAppClicked: app => window.openApp(app)
            onCategoryClicked: (id, name) => window.showCategory(id, name)
        }
    }
    Component {
        id: listPage
        // What the page lists is fixed when it is made: while it fades
        // out, it keeps showing what it showed.
        ListPage {
            query: search.text
            onAppClicked: app => window.openApp(app)
            Component.onCompleted: {
                filter = window.section === "installed" ? AppList.Installed
                       : window.section === "search" ? AppList.Search : AppList.Category;
                category = window.category;
                title = window.section === "installed" ? i18nc("@title page", "Installed")
                      : window.section === "search" ? "" : window.categoryName;
            }
        }
    }
    Component {
        id: appPage
        AppPage {
            onBackClicked: window.back()
            Component.onCompleted: app = window.currentApp
        }
    }
    Component {
        id: updatesPage
        UpdatesPage {
            onAppClicked: app => window.openApp(app)
        }
    }

    // A short message after an action, at the bottom of the page.
    Item {
        id: toast
        property string text: ""
        function show(message) {
            text = message;
            shown = true;
            hideTimer.restart();
        }
        property bool shown: false
        property real progress: shown ? 1 : 0
        Spring on progress {
            preset: Motion.snappy
        }
        x: sidebar.width + Math.round((window.width - sidebar.width - width) / 2)
        y: window.height - height - Tokens.spacing.xl + (1 - progress) * Tokens.spacing.l
        width: Math.min(toastText.implicitWidth + Tokens.spacing.xl * 2, window.width - sidebar.width - Tokens.spacing.xxl * 2)
        height: toastText.implicitHeight + Tokens.spacing.m * 2
        opacity: progress
        visible: progress > 0.01
        scale: 0.96 + 0.04 * progress

        Glass {
            anchors.fill: parent
            radius: Tokens.radius.pill
            backdrop: pages
        }
        Text {
            id: toastText
            anchors.fill: parent
            anchors.leftMargin: Tokens.spacing.xl
            anchors.rightMargin: Tokens.spacing.xl
            verticalAlignment: Text.AlignVCenter
            horizontalAlignment: Text.AlignHCenter
            text: toast.text
            textFormat: Text.PlainText
            wrapMode: Text.WordWrap
            color: Tokens.color.text
            font.family: Tokens.font.family
            font.pixelSize: Tokens.font.label
            font.weight: Tokens.font.medium
        }
        Accessible.role: Accessible.AlertMessage
        Accessible.name: text
        Timer {
            id: hideTimer
            interval: 3500
            onTriggered: toast.shown = false
        }
    }
}
