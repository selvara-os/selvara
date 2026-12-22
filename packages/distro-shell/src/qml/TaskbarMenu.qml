/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQml
import QtQuick

import org.@DISTRO_ID@.design

import ShellPrivate

// The menu of an empty part of the taskbar: its widgets, its settings and
// what one goes to from the bar. The same panel and rows as every other menu
// of the shell; at the pointer, or beside the bar from the keyboard.
ShellPopup {
    id: menu

    property var entries: []
    property int expandedIndex: -1

    // x, y: where in the bar's surface it was asked for; not numbers from
    // the keyboard.
    function openAt(dockWindow, x, y) {
        close();
        barWindow = dockWindow;
        targetScreen = dockWindow.screen;
        const origin = dockWindow.screenOrigin();
        triggerX = origin.x + x;
        triggerY = origin.y + y;
        triggerWidth = 0;
        triggerHeight = 0;
        expandedIndex = -1;
        entries = rowsNow();
        open();
        Qt.callLater(() => rows.firstRow()?.forceActiveFocus());
    }

    readonly property Instantiator faces: Instantiator {
        model: TaskbarWidgets.allIds
        delegate: TaskbarWidgetFace {
            required property string modelData
            widgetId: modelData
        }
    }
    // The widgets this computer can show, and those already chosen.
    function widgetRows() {
        const out = [];
        for (let i = 0; i < faces.count; ++i) {
            const face = faces.objectAt(i);
            const id = face.widgetId;
            const shown = TaskbarWidgets.ids.indexOf(id) >= 0;
            if (face.available || shown)
                out.push({ text: face.name, checkable: true, checked: shown, keepOpen: true,
                    run: () => TaskbarWidgets.setShown(id, TaskbarWidgets.ids.indexOf(id) < 0) });
        }
        return out;
    }
    function taskbarSettings() {
        SessionControl.openSettings("kcm_@DISTRO_ID@_taskbar");
    }
    function rowsNow() {
        return [
            { text: i18nc("@action:inmenu the taskbar's menu", "Add Widget"), iconName: "list-add-symbolic", children: widgetRows() },
            { text: i18nc("@action:inmenu the taskbar's menu", "Edit Widgets"), iconName: "document-edit-symbolic", run: taskbarSettings },
            { kind: "separator" },
            { text: i18nc("@action:inmenu the taskbar's menu", "Show Desktop"), iconName: "user-desktop-symbolic", checkable: true,
              checked: ShowDesktop.active, run: () => ShowDesktop.toggle() },
            { text: i18nc("@action:inmenu the taskbar's menu", "Activity Monitor"), iconName: "utilities-system-monitor-symbolic",
              run: () => AppsModel.launch("@DISTRO_ID@-monitor.desktop") },
            { kind: "separator" },
            { text: i18nc("@action:inmenu the taskbar's menu", "Taskbar Settings"), iconName: "configure-symbolic", run: taskbarSettings },
            { text: i18nc("@action:inmenu the taskbar's menu", "Settings"), iconName: "preferences-system-symbolic",
              run: () => AppsModel.launch("@DISTRO_ID@-settings.desktop") }
        ];
    }

    title: i18nc("@title:window accessible name", "Taskbar Menu")
    panelRadius: Tokens.radius.menu
    besideBar: true
    easesHeight: true
    panelWidth: Math.min(Math.max(sized(Tokens.size.statusMenuWidth * 0.7), rows.implicitWidth + Tokens.spacing.s * 2), maxPanelWidth)
    panelHeight: Math.min(rows.implicitHeight + Tokens.spacing.s * 2, besideHeight)
    panelX: besideX(panelWidth)
    panelY: besideY(panelHeight)

    Flickable {
        anchors.fill: parent
        anchors.margins: Tokens.spacing.s
        contentWidth: width
        contentHeight: rows.implicitHeight
        clip: contentHeight > height
        interactive: contentHeight > height
        boundsBehavior: Flickable.StopAtBounds

        DockMenuRows {
            id: rows
            width: parent.width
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
}
