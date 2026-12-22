/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Controls as QQC2

import org.@DISTRO_ID@.design

// A right-click menu inside the window of a panel (Search, the launcher, the
// App menu): the rows of the shell's other menus (DockMenuRows) on a pane of
// their glass, solid because the panel's own content lies under it. Set
// parent to the item it belongs to and open it with openAt(). Up and Down
// move between the rows, Return chooses, Escape or a click elsewhere closes
// only the menu; it also goes when the panel closes.
QQC2.Popup {
    id: menu

    // The rows, as DockMenu takes them: { text, iconName, kind, enabled,
    // visible, run }.
    property var entries: []
    property string title: ""

    // The panel the menu lies in, and what had the keyboard there.
    property var host: null
    property Item previousFocus: null

    // Opens at a point of the parent, or at its middle when none is given
    // (the keyboard).
    function openAt(position) {
        const at = position || Qt.point(parent.width / 2, parent.height / 2);
        x = Math.round(at.x);
        y = Math.round(at.y);
        host = parent.Window.window;
        previousFocus = host ? host.activeFocusItem : null;
        open();
    }

    modal: true
    dim: false
    focus: true
    closePolicy: QQC2.Popup.CloseOnEscape | QQC2.Popup.CloseOnPressOutside
    // Kept inside the window.
    margins: Tokens.spacing.s
    padding: Tokens.spacing.s
    implicitWidth: Math.max(Tokens.size.statusMenuWidth / 2, rows.implicitWidth + leftPadding + rightPadding)
    implicitHeight: rows.implicitHeight + topPadding + bottomPadding

    onOpened: Qt.callLater(() => rows.firstRow()?.forceActiveFocus())
    onClosed: {
        if (previousFocus && host && host.opened !== false)
            previousFocus.forceActiveFocus();
    }

    Connections {
        target: menu.host
        ignoreUnknownSignals: true
        function onOpenedChanged() {
            if (!menu.host.opened)
                menu.close();
        }
    }

    background: Item {
        Shadow {
            radius: Tokens.radius.menu
        }
        Glass {
            anchors.fill: parent
            radius: Tokens.radius.menu
            fill: Tokens.glass.surface
        }
    }

    contentItem: DockMenuRows {
        id: rows

        entries: menu.entries
        title: menu.title
        onChosen: entry => {
            menu.close();
            entry.run();
        }
    }
}
