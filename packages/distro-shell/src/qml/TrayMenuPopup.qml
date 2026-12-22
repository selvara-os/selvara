/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Layouts

import org.@DISTRO_ID@.design

import ShellPrivate

// The menu of an application's status icon in the taskbar: the same panel
// and rows as every other menu of the bar (ShellPopup, DockMenuRows), fed
// from TrayMenus' rows. A group opens in place under its row.
ShellPopup {
    id: menu

    // What the rows are: a function that asks TrayMenus for them, called
    // again when the application fills a menu.
    property var build: null
    property var entries: []
    property var expandedKeys: []

    function refresh() {
        entries = build ? build() : [];
    }

    // Opens the menu of a status icon, beside the bar the icon is on.
    function openFor(item, builder, onClosed) {
        // The menu this one replaces is closed for its application.
        if (closedHandler) {
            const previous = closedHandler;
            closedHandler = null;
            previous();
        }
        close();
        closedHandler = onClosed || null;
        build = builder;
        expandedKeys = [];
        refresh();
        moveTo(item);
        setTrigger(item);
        open();
        Qt.callLater(focusStart);
    }
    function focusStart() {
        rows.firstRow()?.forceActiveFocus();
    }

    // Called once when the menu closes (a tray item's menu tells its
    // application).
    property var closedHandler: null

    title: i18nc("@title:window accessible name", "Application Menu")
    panelRadius: Tokens.radius.menu
    besideBar: true
    panelWidth: Math.min(Math.max(sized(Tokens.size.statusMenuWidth * 0.7), rows.implicitWidth + Tokens.spacing.s * 2), maxPanelWidth)
    panelHeight: Math.min(rows.implicitHeight + Tokens.spacing.s * 2, besideHeight)
    panelX: besideX(panelWidth)
    panelY: besideY(panelHeight)

    // The surface may get the keyboard after the menu opened.
    onActiveChanged: if (active && opened)
        focusStart()

    onOpenedChanged: if (!opened && closedHandler) {
        const handler = closedHandler;
        closedHandler = null;
        handler();
    }

    Connections {
        target: TrayMenus
        function onRevisionChanged() {
            if (menu.opened)
                Qt.callLater(menu.refresh);
        }
    }

    // Scroll to keep the row with the keyboard in view (a tall menu).
    Connections {
        target: menu
        function onActiveFocusItemChanged() {
            const item = menu.activeFocusItem;
            if (!item || !menu.inRows(item))
                return;
            const spot = item.mapToItem(flick.contentItem, 0, 0);
            if (spot.y < flick.contentY)
                flick.contentY = spot.y;
            else if (spot.y + item.height > flick.contentY + flick.height)
                flick.contentY = spot.y + item.height - flick.height;
        }
    }

    Flickable {
        id: flick

        anchors.fill: parent
        anchors.margins: Tokens.spacing.s
        contentWidth: width
        contentHeight: rows.implicitHeight
        clip: contentHeight > height
        boundsBehavior: Flickable.StopAtBounds
        interactive: contentHeight > height

        DockMenuRows {
            id: rows

            width: flick.width
            entries: menu.entries
            expandedKeys: menu.expandedKeys
            title: menu.title
            onPathToggled: path => {
                const open = menu.expandedKeys.indexOf(path) >= 0;
                menu.expandedKeys = open ? menu.expandedKeys.filter(key => key !== path && !key.startsWith(path + ".")) : menu.expandedKeys.concat([path]);
            }
            onChosen: entry => {
                menu.close();
                TrayMenus.trigger(entry.action);
            }
        }
    }

    function inRows(item) {
        for (let parent = item; parent; parent = parent.parent) {
            if (parent === rows)
                return true;
        }
        return false;
    }
}
