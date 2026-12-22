/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick

import org.kde.kirigami as Kirigami
import org.kde.pipewire as PipeWire
import org.kde.taskmanager as TaskManager

import org.@DISTRO_ID@.design

import ShellPrivate

// A minimized window in the bar, before the Trash, when windows do not
// minimize into their application's icon (ADR-0377): a picture of the
// window with its application's icon in the corner. A click brings the
// window back.
Item {
    id: tile

    required property int index
    required property var model

    required property var tasksModel
    required property int cellSize
    required property int iconSize
    required property QtObject motion
    property real zoom: 1
    // The magnification the icon is drawn for (DockTask.renderZoom).
    property real renderZoom: 1
    // The edge of the screen the bar is on (Dock.qml).
    property string edge: "bottom"
    readonly property bool vertical: edge === "left" || edge === "right"

    readonly property bool hovered: hoverHandler.hovered
    // The label shows the window's title.
    readonly property string appName: model.display || AppsModel.appName(model.AppId || "", model.AppName || "")
    // The bar shows the menu (DockMenu.qml) with these rows.
    signal menuRequested(var rows)
    // The picture in this item's coordinates, for the label beside it.
    readonly property rect iconBox: Qt.rect(frame.x, frame.y, frame.width, frame.height)

    width: vertical ? cellSize : Math.round(cellSize * zoom)
    height: vertical ? Math.round(cellSize * zoom) : cellSize
    activeFocusOnTab: true

    Accessible.role: Accessible.Button
    Accessible.name: appName
    Accessible.description: i18nc("@info:whatsthis state of a dock item", "Minimized window")
    Accessible.onPressAction: restore()
    Keys.onReturnPressed: restore()
    Keys.onEnterPressed: restore()
    Keys.onSpacePressed: restore()
    Keys.onMenuPressed: openMenu()

    function modelIndex() {
        return tasksModel.makeModelIndex(index);
    }

    function restore() {
        const target = modelIndex();
        if (tasksModel.data(target, TaskManager.AbstractTasksModel.IsMinimized)) {
            tasksModel.requestToggleMinimized(target);
        }
        tasksModel.requestActivate(target);
    }

    function openMenu() {
        menuRequested([
            { text: i18nc("@action:inmenu", "Show"), run: () => tile.restore() },
            { text: i18nc("@action:inmenu", "Close"), run: () => tile.tasksModel.requestClose(tile.modelIndex()) },
        ]);
    }

    // The window goes back to the screen from this tile, and minimizes
    // into it again while it shows: the tile's place with the bar at rest
    // (Dock.publishMinimizeTarget).
    property QtObject dockWindow: null
    property real restAlong: 0
    property string restLayout: ""
    function publishGeometry() {
        if (dockWindow) {
            dockWindow.publishMinimizeTarget(tasksModel, modelIndex(), restAlong);
        }
    }
    Timer {
        id: geometryTimer
        interval: 0
        onTriggered: tile.publishGeometry()
    }
    onRestAlongChanged: geometryTimer.restart()
    onRestLayoutChanged: geometryTimer.restart()
    Component.onCompleted: geometryTimer.restart()

    HoverHandler {
        id: hoverHandler
    }

    TapHandler {
        id: tapHandler
        acceptedButtons: Qt.LeftButton
        onTapped: tile.restore()
    }

    TapHandler {
        acceptedButtons: Qt.RightButton
        onTapped: tile.openMenu()
    }

    Rectangle {
        id: frame

        width: Math.round(tile.iconSize * tile.zoom)
        height: width
        // At the edge side of the item; magnified, it grows away from it.
        readonly property int inset: Math.round((tile.cellSize - tile.iconSize) / 2) + Tokens.size.taskbarIconLift
        x: !tile.vertical ? Math.round((parent.width - width) / 2) : tile.edge === "left" ? inset : parent.width - inset - width
        y: tile.vertical ? Math.round((parent.height - height) / 2) : tile.edge === "top" ? inset : parent.height - inset - height
        radius: Tokens.radius.tile
        // The window's own picture needs no plate behind it.
        color: thumbnail.visible && thumbnail.ready ? "transparent" : Tokens.color.control
        clip: true

        property real press: tapHandler.pressed ? 0.92 : 1
        Spring on press {
            preset: Motion.micro
        }
        scale: press

        // KWin's picture of the window (it keeps one of a minimized
        // window); the application's icon until it arrives.
        PipeWire.PipeWireSourceItem {
            id: thumbnail
            anchors.fill: parent
            anchors.margins: Tokens.spacing.xxs
            visible: SessionControl.sessionType !== "x11"
            nodeId: visible ? screencast.nodeId : 0

            TaskManager.ScreencastingRequest {
                id: screencast
                uuid: SessionControl.sessionType !== "x11" ? ((tile.model.WinIdList || [])[0] || "") : ""
            }
        }

        // Drawn at one size per state and scaled to the slot, so the
        // magnification does not rasterise the icon again every frame
        // (ADR-0416, as DockTask).
        Item {
            readonly property int size: Math.round(tile.iconSize * tile.renderZoom)
            anchors.centerIn: parent
            width: size
            height: size
            scale: frame.width / Math.max(1, size)
            visible: !thumbnail.visible || !thumbnail.ready

            Kirigami.Icon {
                anchors.centerIn: parent
                width: Math.round(parent.width * 0.6)
                height: width
                source: tile.model.decoration
            }
        }
    }

    // The application's icon in the corner of the picture.
    Kirigami.Icon {
        width: Math.round(frame.width * 0.42)
        height: width
        x: frame.x + frame.width - width * 0.8
        y: frame.y + frame.height - height * 0.8
        source: tile.model.decoration
        visible: thumbnail.visible && thumbnail.ready
    }

    // Keyboard focus ring.
    Rectangle {
        anchors.fill: frame
        anchors.margins: -Tokens.spacing.xs
        radius: Tokens.radius.l
        color: "transparent"
        border.width: 2
        border.color: Tokens.color.focusRing
        visible: tile.activeFocus
    }
}
