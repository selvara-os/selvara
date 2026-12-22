/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick

import org.@DISTRO_ID@.design

import ShellPrivate

// The right-click menu of a desktop widget: a panel of the shell like the
// dock's menu, with the same rows (DockMenuRows), born at the pointer. The
// rows are { text, enabled, visible, run: function, children: [rows] }.
// The empty desktop has its own menu (DesktopMenu).
ShellPopup {
    id: menu

    property var entries: []
    property int expandedIndex: -1

    // The pointer's place on the screen.
    function openAtPoint(screen, x, y, rows) {
        if (opened)
            close();
        targetScreen = screen;
        entries = rows;
        expandedIndex = -1;
        triggerX = x;
        triggerY = y;
        triggerWidth = 0;
        pointer = Qt.point(x, y);
        open();
    }
    property point pointer: Qt.point(0, 0)

    title: i18nc("@title:window accessible name", "Desktop Menu")
    panelRadius: Tokens.radius.menu
    panelWidth: Math.min(Math.max(sized(Tokens.size.statusMenuWidth / 2), rows.implicitWidth + Tokens.spacing.s * 2), maxPanelWidth)
    // Placed from its own height (below), so it is bounded by the screen
    // and not by where it ends up.
    panelHeight: Math.min(rows.implicitHeight + Tokens.spacing.s * 2, maxPanelHeight)
    // At the pointer, kept inside the screen.
    panelX: Math.max(Tokens.size.panelGap, Math.min(pointer.x, screenWidth - panelWidth - Tokens.size.panelGap))
    panelY: Math.max(Tokens.size.panelGap, Math.min(pointer.y, screenHeight - panelHeight - Tokens.size.panelGap))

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
