/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Layouts

import org.@DISTRO_ID@.design

import ShellPrivate

// A status menu of the taskbar (Bluetooth, sound),
// as on macOS (ADR-0214): a title with an optional switch, the rows the
// menu adds, and a settings row at the end. Every status menu is built from
// this one, so they share size, spacing and behaviour.
ShellPopup {
    id: menu

    // The switch next to the title, hidden unless switchVisible.
    property bool switchVisible: false
    property bool switchChecked: false
    property bool switchEnabled: true
    // The last row; hidden when empty.
    property string settingsText: ""
    default property alias rowsData: rows.data
    readonly property Item firstFocus: header.focusItem

    signal switchToggled(bool checked)
    signal settingsRequested()

    onOpenedChanged: if (opened) Qt.callLater(() => header.focusItem.forceActiveFocus())

    easesHeight: true
    panelWidth: Math.min(sized(Tokens.size.statusMenuWidth), maxPanelWidth)
    panelRadius: Tokens.radius.menu
    besideBar: true
    panelHeight: Math.min(column.implicitHeight + Tokens.spacing.s * 2, besideHeight)
    panelX: besideX(panelWidth)
    panelY: besideY(panelHeight)

    // The header, the rows and the settings row arrive one after another.
    Entrance {
        id: headerEntrance
        trigger: menu.openings
        order: 1
    }
    Entrance {
        id: rowsEntrance
        trigger: menu.openings
        order: 3
    }

    ColumnLayout {
        id: column

        anchors.fill: parent
        anchors.margins: Tokens.spacing.s
        spacing: 0

        Accessible.role: Accessible.PopupMenu
        Accessible.name: menu.title

        Keys.onUpPressed: nextItemInFocusChain(false).forceActiveFocus()
        Keys.onDownPressed: nextItemInFocusChain(true).forceActiveFocus()

        MenuHeader {
            id: header
            Layout.fillWidth: true
            opacity: headerEntrance.opacity
            transform: Translate {
                y: headerEntrance.offset
            }
            text: menu.title
            switchVisible: menu.switchVisible
            checked: menu.switchChecked
            switchEnabled: menu.switchEnabled
            onToggled: checked => menu.switchToggled(checked)
        }

        ColumnLayout {
            id: rows
            Layout.fillWidth: true
            spacing: 0
            opacity: rowsEntrance.opacity
            transform: Translate {
                y: rowsEntrance.offset
            }
        }

        MenuSeparator {
            visible: menu.settingsText.length > 0
        }
        MenuRow {
            Layout.fillWidth: true
            visible: menu.settingsText.length > 0
            text: menu.settingsText
            arrival: menu.openings
            order: 5
            onClicked: {
                menu.close();
                menu.settingsRequested();
            }
        }
    }
}
