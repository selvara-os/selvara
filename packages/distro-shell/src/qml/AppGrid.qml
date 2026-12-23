/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts

import org.@DISTRO_ID@.design

import ShellPrivate

// The application grid shared by the launcher and Spotlight's Applications
// mode (docs/brief.md 5.4, 5.5): category chips, a favorites row (the
// applications pinned to the dock), a divider and the full grid.
ColumnLayout {
    id: appGrid

    required property var appsModel
    // Hidden while searching, like Spotlight.
    property bool showFavorites: appsModel.filterText.length === 0
    property int cellSize: Tokens.size.appGridCell
    property int iconSize: Tokens.size.appGridIcon
    // The height the grid may take at most; the favorites are decided from
    // it, never from the height the grid then gets.
    property real roomHeight: height
    // The height that shows whole rows only, as many as fit in roomHeight
    // and no more than there are applications: no cut row, no empty band.
    readonly property real fittedHeight: {
        const columns = Math.max(1, Math.floor(width / cellSize));
        const header = chipFlick.height + spacing
            + (favoritesShown ? favoritesHeight + spacing : 0);
        const fitting = Math.max(1, Math.floor((roomHeight - header) / cellSize));
        const wanted = Math.max(1, Math.ceil(gridView.count / columns));
        return header + Math.min(fitting, wanted) * cellSize;
    }
    // The favorites give way when two whole rows of the grid no longer fit
    // under them: one lonely row looks cut off.
    readonly property bool favoritesShown: showFavorites && favorites.length > 0
        && roomHeight - chipFlick.height - favoritesHeight - spacing * 2 >= cellSize * 2
    // The tiles arrive one after another when the panel opens or the
    // category changes.
    property int arrival: 0
    property bool arriving: false
    function arrive() {
        if (Motion.reduced)
            return;
        arriving = true;
        arrival += 1;
        arrivalEnd.restart();
    }
    Timer {
        id: arrivalEnd
        interval: 500
        onTriggered: appGrid.arriving = false
    }
    readonly property alias grid: gridView

    signal launched()
    // One of the tiles is being dragged out (to the dock).
    property bool dragging: false

    function launch(desktopId) {
        appsModel.launch(desktopId);
        launched();
    }

    // Launches the current (or first) grid item.
    function launchCurrent() {
        const item = gridView.currentItem;
        if (item) {
            launch(item.desktopId);
        }
    }

    // The menu of the current item, from the keyboard: the grid takes the
    // keyboard, so the item it belongs to shows.
    function openCurrentMenu() {
        gridView.forceActiveFocus();
        gridView.positionViewAtIndex(gridView.currentIndex, GridView.Contain);
        if (gridView.currentItem) {
            gridView.currentItem.openMenu();
        }
    }

    spacing: Tokens.spacing.l

    // The pinned applications shown above the grid: one row, as many as fit
    // the width.
    readonly property var favorites: Settings.launchers
        .filter(url => url.startsWith("applications:"))
        .map(url => appGrid.appsModel.application(url.substring(13)))
        .filter(app => app.desktopId !== undefined)
        .slice(0, Math.max(1, Math.floor(appGrid.width / appGrid.cellSize)))
    // The height of the favorites block: its title, one row, the line.
    readonly property real favoritesHeight: favoritesTitle.implicitHeight + cellSize + 1 + Tokens.spacing.s * 2

    // The categories on one line; a row that scrolls sideways when they do
    // not fit (Nightly 4, item 21).
    Flickable {
        id: chipFlick
        Layout.fillWidth: true
        implicitHeight: chipRow.implicitHeight
        contentWidth: chipRow.implicitWidth
        contentHeight: chipRow.implicitHeight
        clip: true
        flickableDirection: Flickable.HorizontalFlick
        boundsBehavior: Flickable.StopAtBounds
        Accessible.role: Accessible.List
        Accessible.name: i18nc("@title", "Categories")
        // A row that is only a little too wide gives up padding, so the last
        // category is whole; a much wider one keeps its padding and scrolls.
        readonly property real contentSum: {
            let sum = 0;
            for (let i = 0; i < chips.count; ++i) {
                const chip = chips.itemAt(i);
                if (chip)
                    sum += chip.implicitContentWidth;
            }
            return sum;
        }
        readonly property real fittingPadding: chips.count > 0
            ? Math.floor((width - contentSum - chipRow.spacing * (chips.count - 1)) / (2 * chips.count)) : 0
        readonly property bool squeeze: width > 0 && fittingPadding >= Tokens.spacing.s
            && fittingPadding < paddingReference.leftPadding
        QQC2.ScrollBar.horizontal: QQC2.ScrollBar {
            policy: chipFlick.contentWidth > chipFlick.width ? QQC2.ScrollBar.AsNeeded : QQC2.ScrollBar.AlwaysOff
        }
        WheelHandler {
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            onWheel: event => {
                if (chipFlick.contentWidth <= chipFlick.width)
                    return;
                const delta = event.pixelDelta.x || event.pixelDelta.y || event.angleDelta.x || event.angleDelta.y;
                chipFlick.contentX = Math.max(0, Math.min(chipFlick.contentWidth - chipFlick.width,
                                                         chipFlick.contentX - delta));
                event.accepted = true;
            }
        }

        Row {
            id: chipRow
            spacing: Tokens.spacing.s

            Repeater {
                id: chips
                model: [{ id: "", name: i18nc("@item:inlistbox all application categories", "All") }].concat(appGrid.appsModel.categories)
                delegate: QQC2.Button {
                    id: categoryButton
                    required property var modelData
                    leftPadding: chipFlick.squeeze ? chipFlick.fittingPadding : paddingReference.leftPadding
                    rightPadding: leftPadding
                    implicitWidth: chipFlick.squeeze ? implicitContentWidth + leftPadding + rightPadding
                        : Math.max(implicitBackgroundWidth + leftInset + rightInset,
                                   implicitContentWidth + leftPadding + rightPadding)
                    text: modelData.name
                    checkable: true
                    checked: appGrid.appsModel.filterCategory === modelData.id
                    flat: !checked
                    font.family: Tokens.font.family
                    font.pixelSize: Tokens.font.footnote
                    contentItem: Text {
                        text: categoryButton.text
                        textFormat: Text.PlainText
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                        font: categoryButton.font
                        color: categoryButton.checked ? Tokens.color.textOnAccent : Tokens.color.text
                    }
                    scale: down && !Motion.reduced ? 0.94 : 1
                    Spring on scale {
                        preset: Motion.micro
                    }
                    onClicked: {
                        appGrid.appsModel.filterCategory = modelData.id;
                        appGrid.arrive();
                    }
                    onActiveFocusChanged: if (activeFocus) {
                        if (x < chipFlick.contentX)
                            chipFlick.contentX = x;
                        else if (x + width > chipFlick.contentX + chipFlick.width)
                            chipFlick.contentX = x + width - chipFlick.width;
                    }
                }
            }
        }
    }

    // The padding a category chip has when nothing squeezes it.
    QQC2.Button {
        id: paddingReference
        visible: false
        Accessible.ignored: true
        flat: true
    }

    ColumnLayout {
        id: favoritesBlock
        Layout.fillWidth: true
        // The favorites give way when a whole row of the grid no longer fits
        // under them: the grid is never pushed out of the panel.
        visible: appGrid.favoritesShown
        spacing: Tokens.spacing.s

        Text {
            id: favoritesTitle
            text: i18nc("@title", "Favorites")
            textFormat: Text.PlainText
            color: Tokens.color.textSecondary
            font.family: Tokens.font.family
            font.pixelSize: Tokens.font.footnote
            font.weight: Tokens.font.semibold
        }

        Row {
            spacing: 0

            Repeater {
                id: favoritesRow
                model: appGrid.favorites
                delegate: AppTile {
                    required property var modelData
                    required property int index
                    // In the columns of the grid below.
                    width: gridView.cellWidth
                    height: appGrid.cellSize
                    iconSize: appGrid.iconSize
                    order: index
                    arrival: appGrid.arrival
                    name: modelData.name
                    iconName: modelData.iconName
                    desktopId: modelData.desktopId
                    onActivated: appGrid.launch(desktopId)
                    onLaunchedFromMenu: appGrid.launched()
                    onDraggingChanged: appGrid.dragging = dragging
                }
            }
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 1
            color: Tokens.color.separator
        }
    }

    // The grid ends on a whole row: the room left over under it stays
    // empty, so no row is cut by the panel (Nightly 4, item 22).
    Item {
        id: gridHolder
        Layout.fillWidth: true
        Layout.fillHeight: true

    GridView {
        id: gridView

        width: parent.width
        height: Math.floor(parent.height / appGrid.cellSize) * appGrid.cellSize
        clip: true
        cellWidth: Math.floor(width / Math.max(1, Math.floor(width / appGrid.cellSize)))
        cellHeight: appGrid.cellSize
        model: appGrid.appsModel
        keyNavigationEnabled: true
        boundsBehavior: Flickable.StopAtBounds
        highlightMoveDuration: 0
        Accessible.role: Accessible.List
        Accessible.name: i18nc("@title", "Applications")

        Keys.onReturnPressed: appGrid.launchCurrent()
        Keys.onEnterPressed: appGrid.launchCurrent()
        Keys.onPressed: event => {
            if (event.key === Qt.Key_Menu || (event.key === Qt.Key_F10 && (event.modifiers & Qt.ShiftModifier))) {
                appGrid.openCurrentMenu();
                event.accepted = true;
            }
        }

        delegate: AppTile {
            required property var model
            required property int index
            iconSize: appGrid.iconSize
            order: index + 4
            arrival: appGrid.arrival
            // Tiles made while the grid arrives come in with it.
            Component.onCompleted: if (appGrid.arriving) enter()
            width: gridView.cellWidth
            height: gridView.cellHeight
            name: model.name
            iconName: model.iconName
            desktopId: model.desktopId
            current: GridView.isCurrentItem && gridView.activeFocus
            onActivated: appGrid.launch(desktopId)
            onLaunchedFromMenu: appGrid.launched()
            onDraggingChanged: appGrid.dragging = dragging
        }

        QQC2.ScrollBar.vertical: QQC2.ScrollBar {}
    }
    }
}
