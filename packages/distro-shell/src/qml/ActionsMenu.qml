/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Layouts

import org.@DISTRO_ID@.design

import ShellPrivate

// The Actions menu (ADR-0461), opened with its shortcut: the actions of the
// user's list that are available now, each saying what it acts on. Beside
// the taskbar, on the same spring as its other menus.
ShellPopup {
    id: menu

    // Opens the menu, from a button or (without one) from the keyboard, at
    // the end of the bar; closes it when it is open.
    function requestOpen(source) {
        if (!opened && Actions.count === 0)
            return;
        if (source) {
            moveTo(source);
            setTrigger(source);
        } else if (!opened) {
            barWindow = null;
            triggerX = NaN;
            triggerY = NaN;
            triggerWidth = 0;
            targetScreen = Qt.binding(() => ScreenGuard.primary);
        }
        toggle();
    }

    Connections {
        target: Actions
        function onMenuRequested() {
            menu.requestOpen();
        }
    }

    onOpenedChanged: {
        if (opened)
            Qt.callLater(() => {
                const first = repeater.itemAt(0);
                if (first)
                    first.forceActiveFocus();
            });
    }

    title: i18nc("@title:window accessible name", "Actions Menu")
    besideBar: true
    panelWidth: Math.min(sized(300), maxPanelWidth)
    panelHeight: Math.min(rows.implicitHeight + Tokens.spacing.s * 2, besideHeight)
    panelX: besideX(panelWidth)
    panelY: besideY(panelHeight)

    ColumnLayout {
        id: rows

        anchors.fill: parent
        anchors.margins: Tokens.spacing.s
        spacing: 0

        Accessible.role: Accessible.PopupMenu
        Accessible.name: i18nc("@info:whatsthis accessible name", "Actions menu")

        // Up and Down move between the rows.
        Keys.onUpPressed: nextItemInFocusChain(false).forceActiveFocus()
        Keys.onDownPressed: nextItemInFocusChain(true).forceActiveFocus()

        Repeater {
            id: repeater
            model: Actions
            delegate: MenuRow {
                required property var model
                Layout.fillWidth: true
                text: model.text
                iconName: model.iconName
                hint: model.shortcut
                onClicked: {
                    const id = model.actionId;
                    menu.close();
                    Actions.trigger(id);
                }
            }
        }
    }
}
