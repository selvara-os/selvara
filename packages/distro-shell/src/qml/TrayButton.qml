/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick

import org.@DISTRO_ID@.design

import ShellPrivate

import "TrayKeys.js" as TrayKeys

// A background application's icon, on the taskbar or in the grid: a click
// acts, a right click (or the Menu key) opens its menu, the middle button
// and the wheel go to the application, and a drag moves it between the bar
// and the grid.
StatusButton {
    id: trayButton

    required property int index
    required property var itemId
    required property var title
    required property var toolTip
    required property var icon
    required property var status
    required property bool mask

    readonly property string key: TrayKeys.keyOf(itemId, title)
    readonly property bool pinned: TaskbarWidgets.trayPinned.indexOf(key) >= 0
    readonly property bool wantsAttention: status === "NeedsAttention"
    // Where the application's menu opens from.
    property Item anchorItem: trayButton
    // In the grid while choosing: a click keeps the icon on the bar or
    // puts it back.
    property bool choosing: false
    signal used()
    signal dragging(bool active)

    iconSource: icon
    iconMask: mask
    accessibleName: toolTip
    accessibleDescription: wantsAttention ? i18nc("@info:status a background application", "Needs attention") : ""
    onActivated: {
        if (choosing) {
            TaskbarWidgets.setTrayPinned(key, !pinned);
            return;
        }
        Tray.activate(index, anchorItem);
        used();
    }
    onContextRequested: {
        Tray.contextMenu(index, anchorItem);
        used();
    }
    onMiddleClicked: Tray.secondaryActivate(index, anchorItem)
    Keys.onMenuPressed: contextRequested()
    Keys.onPressed: event => {
        if (event.key === Qt.Key_F10 && (event.modifiers & Qt.ShiftModifier)) {
            contextRequested();
            event.accepted = true;
        }
    }
    WheelHandler {
        onWheel: event => Tray.scroll(trayButton.index, event.angleDelta.y !== 0 ? event.angleDelta.y : event.angleDelta.x, event.angleDelta.y === 0)
    }

    Drag.dragType: Drag.Automatic
    Drag.supportedActions: Qt.MoveAction
    Drag.mimeData: ({ "application/x-@DISTRO_ID@-tray": trayButton.key })
    Drag.hotSpot.x: width / 2
    Drag.hotSpot.y: height / 2
    Drag.onDragFinished: dragging(false)
    DragHandler {
        id: dragHandler
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        target: null
        onActiveChanged: {
            if (!active)
                return;
            trayButton.dragging(true);
            trayButton.grabToImage(result => {
                trayButton.Drag.imageSource = result.url;
                if (dragHandler.active)
                    trayButton.Drag.active = true;
            });
        }
    }

    // The dot of an icon that asks for attention.
    Rectangle {
        visible: trayButton.wantsAttention
        anchors.top: parent.top
        anchors.right: parent.right
        anchors.margins: Tokens.spacing.xs
        width: Tokens.spacing.s
        height: width
        radius: width / 2
        color: Tokens.color.accent
        Accessible.ignored: true
    }
}
