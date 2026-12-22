/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Layouts

import org.@DISTRO_ID@.design

import ShellPrivate

// The right-click menu of a taskbar icon (docs/beta1-spec.md 2.1, ADR-0438):
// a panel of the shell like every other menu, centred on the icon, as wide
// and as tall as its rows, and above everything (a surface of its own, so
// a badge of the next icon never shows through it). The icon that opened
// it supplies the rows: { text, kind: "item" (the default) or "separator",
// checkable, checked, enabled, visible, run: function, children: [rows] }.
// A row with children opens them in place under it.
ShellPopup {
    id: menu

    // The bar the menu belongs to: its edge, its place on the screen.
    required property var dockWindow
    property var entries: []
    // The row whose children are shown, -1 for none.
    property int expandedIndex: -1
    // The icon the menu was opened from, in screen pixels.
    property rect iconRect: Qt.rect(0, 0, 0, 0)

    // Opens the menu for an icon of the bar; item has an iconBox (its
    // icon in its own coordinates).
    function openFor(item, rows) {
        entries = rows;
        expandedIndex = -1;
        const local = item.mapToItem(dockWindow.contentItem, item.iconBox.x, item.iconBox.y);
        const origin = dockWindow.screenOrigin();
        iconRect = Qt.rect(origin.x + local.x, origin.y + local.y, item.iconBox.width, item.iconBox.height);
        triggerX = iconRect.x + iconRect.width / 2;
        triggerY = iconRect.y + iconRect.height / 2;
        triggerWidth = iconRect.width;
        triggerHeight = iconRect.height;
        barWindow = dockWindow;
        moveTo(item);
        open();
    }

    title: i18nc("@title:window accessible name", "Application Menu")
    panelRadius: Tokens.radius.menu
    besideBar: true
    panelWidth: Math.min(Math.max(sized(Tokens.size.statusMenuWidth / 2), rows.implicitWidth + Tokens.spacing.s * 2), maxPanelWidth)
    panelHeight: Math.min(rows.implicitHeight + Tokens.spacing.s * 2, besideHeight)
    panelX: besideX(panelWidth)
    panelY: besideY(panelHeight)

    onOpenedChanged: if (opened) Qt.callLater(() => rows.firstRow()?.forceActiveFocus())

    DockMenuRows {
        id: rows

        anchors.fill: parent
        anchors.margins: Tokens.spacing.s
        entries: menu.entries
        expandedIndex: menu.expandedIndex
        title: menu.title
        onGroupToggled: position => menu.expandedIndex = menu.expandedIndex === position ? -1 : position
        onChosen: entry => {
            menu.close();
            entry.run();
        }
    }
}
