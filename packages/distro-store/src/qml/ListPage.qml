// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts

import org.@DISTRO_ID@.design

import StorePrivate

// A grid of apps: a category, the results of a search, or what is
// installed. Only the cards on screen are made, so long lists stay quick.
Item {
    id: page

    property alias filter: apps.filter
    property alias category: apps.category
    property alias query: apps.query
    property string title: ""

    signal appClicked(App app)

    // For the search field: Enter opens the first result, Down moves into
    // the grid.
    function firstApp() {
        return apps.get(0);
    }
    function focusFirst() {
        grid.currentIndex = 0;
        grid.forceActiveFocus(Qt.TabFocusReason);
    }

    AppList {
        id: apps
    }

    readonly property string heading: filter === AppList.Search
        ? i18nc("@title search results, %1 the text searched", "Results for “%1”", query.trim())
        : title

    GridView {
        id: grid
        anchors.fill: parent
        anchors.leftMargin: Tokens.spacing.xxl - Tokens.spacing.m / 2
        anchors.rightMargin: Tokens.spacing.xxl - Tokens.spacing.m / 2
        clip: true
        model: apps
        boundsBehavior: Flickable.StopAtBounds
        keyNavigationEnabled: true
        QQC2.ScrollBar.vertical: QQC2.ScrollBar {}

        readonly property int columns: Math.max(1, Math.floor(width / 320))
        cellWidth: Math.floor(width / columns)
        cellHeight: 148

        header: ColumnLayout {
            width: grid.width
            spacing: Tokens.spacing.m
            Item {
                Layout.preferredHeight: Tokens.spacing.xxl - Tokens.spacing.m
            }
            Text {
                Layout.fillWidth: true
                Layout.leftMargin: Tokens.spacing.m / 2
                Layout.rightMargin: Tokens.spacing.m / 2
                text: page.heading
                textFormat: Text.PlainText
                wrapMode: Text.WordWrap
                color: Tokens.color.text
                font.family: Tokens.font.family
                font.pixelSize: Tokens.font.largeTitle
                font.weight: Tokens.font.semibold
                Accessible.role: Accessible.Heading
                Accessible.name: text
            }
            Repeater {
                model: Store.notices
                delegate: Notice {
                    required property var modelData
                    Layout.leftMargin: Tokens.spacing.m / 2
                    Layout.rightMargin: Tokens.spacing.m / 2
                    text: modelData.text
                    details: modelData.details
                }
            }
            EmptyState {
                Layout.fillWidth: true
                Layout.topMargin: Tokens.spacing.huge
                visible: apps.count === 0
                busy: Store.loading
                icon: page.filter === AppList.Search ? "search-symbolic" : "system-software-install-symbolic"
                title: Store.loading ? i18nc("@info", "Reading the list of apps…")
                     : page.filter === AppList.Search ? i18nc("@info, %1 the text searched", "No apps match “%1”.", page.query.trim())
                     : page.filter === AppList.Installed ? i18nc("@info", "No apps installed yet")
                     : i18nc("@info", "No apps in this category yet")
                text: Store.loading ? ""
                    : !Store.online ? i18nc("@info", "More apps appear when this computer is connected to the internet.")
                    : page.filter === AppList.Installed ? i18nc("@info", "Apps you install from the Store appear here.")
                    : page.filter === AppList.Search ? i18nc("@info", "Check the spelling, or try a shorter or different word.")
                    : i18nc("@info", "Check back later: new apps are added all the time.")
            }
            Item {
                Layout.preferredHeight: Tokens.spacing.s
            }
        }
        footer: Item {
            width: grid.width
            height: Tokens.spacing.xxl
        }

        delegate: Item {
            id: cell
            required property App app
            required property int index
            width: grid.cellWidth
            height: grid.cellHeight
            AppTile {
                anchors.fill: parent
                anchors.margins: Tokens.spacing.m / 2
                app: cell.app
                summaryLines: 3
                focus: cell.GridView.isCurrentItem
                onClicked: page.appClicked(cell.app)
                Keys.onReturnPressed: page.appClicked(cell.app)
            }
        }
    }
}
