/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick

import org.kde.kirigami as Kirigami

import org.@DISTRO_ID@.design

import ShellPrivate

// A button of the taskbar that is not a task: a recently opened application.
Item {
    id: button

    required property int cellSize
    required property int iconSize
    required property QtObject motion
    required property string iconName
    required property string appName
    property real zoom: 1
    // The magnification the icon is drawn for (DockTask.renderZoom).
    property real renderZoom: 1
    // The edge of the screen the bar is on (Dock.qml): the icon keeps to the
    // edge and grows and opens its menu away from it.
    property string edge: "bottom"
    readonly property bool vertical: edge === "left" || edge === "right"

    readonly property bool hovered: hover.hovered
    // The icon in this item's coordinates, for the label beside it.
    readonly property rect iconBox: Qt.rect(icon.x, icon.y, icon.width, icon.height)

    signal activated()

    // A button that stands for an application (the bar's recent ones) has
    // the application's menu; the launcher's button has none.
    property string menuDesktopId: ""
    // The bar shows the menu (DockMenu.qml) with these rows.
    signal menuRequested(var rows)
    function openMenu() {
        if (menuDesktopId.length === 0)
            return;
        const id = menuDesktopId;
        const addable = DesktopShortcuts.canAddApplication(id);
        menuRequested([
            { text: i18nc("@action:inmenu", "Open"), run: () => AppsModel.launch(id) },
            { kind: "separator", visible: addable },
            {
                text: i18nc("@action:inmenu puts a link to an application or file on the desktop", "Add to Desktop"),
                visible: addable,
                run: () => DesktopShortcuts.addApplication(id),
            },
        ]);
    }

    width: vertical ? cellSize : Math.round(cellSize * zoom)
    height: vertical ? Math.round(cellSize * zoom) : cellSize
    activeFocusOnTab: true

    Accessible.role: Accessible.Button
    Accessible.name: appName
    Accessible.onPressAction: activated()
    Keys.onReturnPressed: activated()
    Keys.onSpacePressed: activated()
    Keys.onPressed: event => {
        if (event.key === Qt.Key_Menu || (event.key === Qt.Key_F10 && (event.modifiers & Qt.ShiftModifier))) {
            button.openMenu();
            event.accepted = true;
        }
    }

    HoverHandler {
        id: hover
    }

    TapHandler {
        id: tap
        onTapped: button.activated()
    }

    TapHandler {
        enabled: button.menuDesktopId.length > 0
        acceptedButtons: Qt.RightButton
        onTapped: button.openMenu()
    }

    // The ground under the pointer, as the applications' buttons have.
    Rectangle {
        visible: hover.hovered
        anchors.centerIn: parent
        width: button.vertical ? Tokens.size.taskbarButtonHeight : Tokens.size.taskbarButton
        height: button.vertical ? Tokens.size.taskbarButton : Tokens.size.taskbarButtonHeight
        radius: Tokens.radius.taskbarButton
        color: Qt.alpha(Tokens.color.text, Tokens.dark ? 0.10 : 0.07)
    }

    // The application's icon, placed as a task's (DockTask.iconSlot).
    Item {
        id: icon

        width: Math.round(button.iconSize * button.zoom)
        height: width
        readonly property int inset: Math.round((button.cellSize - button.iconSize) / 2) + Tokens.size.taskbarIconLift
        x: !button.vertical ? Math.round((parent.width - width) / 2) : button.edge === "left" ? inset : parent.width - inset - width
        y: button.vertical ? Math.round((parent.height - height) / 2) : button.edge === "top" ? inset : parent.height - inset - height
        property real press: tap.pressed ? 0.92 : 1
        Spring on press {
            preset: Motion.micro
        }
        scale: press

        // Drawn at one size per state and scaled to the slot, so the
        // magnification does not rasterise the icon again every frame
        // (ADR-0416, as DockTask).
        Item {
            readonly property int size: Math.round(button.iconSize * button.renderZoom)
            anchors.centerIn: parent
            width: size
            height: size
            scale: icon.width / Math.max(1, size)

            Kirigami.Icon {
                anchors.fill: parent
                // The application's original icon when it has one.
                readonly property url original: AppsModel.iconTheme >= 0 ? AppsModel.originalIconUrl(button.iconName, width) : ""
                source: original.toString().length > 0 ? original : button.iconName
            }
        }
    }

    Rectangle {
        anchors.fill: icon
        anchors.margins: -Tokens.spacing.xs
        radius: Tokens.radius.l
        color: "transparent"
        border.width: 2
        border.color: Tokens.color.focusRing
        visible: button.activeFocus
    }
}
