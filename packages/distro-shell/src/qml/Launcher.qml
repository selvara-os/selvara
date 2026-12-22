/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Effects
import QtQuick.Window
import QtQuick.Controls as QQC2

import org.kde.kirigami as Kirigami

import org.@DISTRO_ID@.design

import ShellPrivate

// The application launcher (docs/brief.md 5.5, ADR-0160, ADR-0161), in one of
// two styles chosen in Settings > Desktop & Dock and in the Welcome app:
//  - "panel" (default): a glass panel above the dock that grows from the
//    launcher's dock icon; the grid fits the panel's width and scrolls;
//  - "fullscreen": Launchpad style over the dimmed desktop, centred pages
//    with page dots, turned by swiping, scrolling or the keys.
// Both share the arrangement (LaunchpadModel: order and folders), the
// search field on top, folders made by dropping one icon onto another, and
// the rule that no icon is ever cut.
ShellPopup {
    id: launcher

    // Where the taskbar's logo is, the edge the bar is on and how much room
    // the bar takes along it; set by the shell.
    property real dockIconX: screenWidth / 2
    property real dockIconY: screenHeight - dockSpace / 2
    property string dockEdge: "bottom"
    property real dockSpace: Tokens.size.dockIcon * 2
    // The room the dock takes along each edge.
    readonly property real dockBottom: dockEdge === "bottom" ? dockSpace : 0
    readonly property real dockTop: dockEdge === "top" ? dockSpace : 0
    readonly property real dockLeft: dockEdge === "left" ? dockSpace : 0
    readonly property real dockRight: dockEdge === "right" ? dockSpace : 0

    readonly property bool fullScreen: Settings.launcherStyle === "fullscreen"
    readonly property var items: LaunchpadModel.items
    readonly property bool searching: search.text.length > 0

    // Sizes: Launchpad proportions full screen, dock-panel sizes otherwise.
    readonly property int iconSize: fullScreen ? sized(Tokens.size.launchpadIcon) : sized(Tokens.size.appGridIcon)
    readonly property int labelSize: fullScreen ? Tokens.font.headline : Tokens.font.footnote
    readonly property int cellWidth: fullScreen ? Math.floor(Math.min(sized(Tokens.size.launchpadCellWidth), area.width / columns)) : sized(Tokens.size.appGridCell)
    readonly property int cellHeight: iconSize + labelSize * 2 + Tokens.spacing.xl * 2
    readonly property int widestColumns: fullScreen
        ? Math.max(3, Math.min(7, Math.floor(area.width / sized(Tokens.size.launchpadCellWidth))))
        : Math.max(3, Math.floor(area.width / sized(Tokens.size.appGridCell)))
    // Full screen with everything on one page: as many columns as the
    // rows need, so a few applications make a compact, balanced block in
    // the middle and not a full-width row with a stray second one
    // (ADR-0439).
    readonly property int columns: {
        if (!fullScreen || items.length > widestColumns * rows)
            return widestColumns;
        const neededRows = Math.max(1, Math.ceil(items.length / widestColumns));
        return Math.max(1, Math.ceil(items.length / neededRows));
    }
    readonly property int rows: fullScreen ? Math.max(2, Math.min(5, Math.floor(area.height / cellHeight))) : 1
    readonly property int perPage: fullScreen ? columns * rows : Math.max(1, items.length)
    readonly property int pageCount: Math.max(1, Math.ceil(items.length / perPage))

    // Index into items of the keyboard selection, -1 for none, and of the
    // open folder.
    property int selected: -1
    property int openFolder: -1

    // An application dragged onto the dock: pin it where it was let go
    // (docs/beta1-spec.md 8.5), at that point of the screen.
    signal pinRequested(string desktopId, real screenX, real screenY)

    // The right-click menu of an application, made when it opens and
    // destroyed when it closes (AppTile.qml, ADR-0416). At a point of
    // parentItem, or at its middle for the keyboard.
    function openAppMenu(parentItem, desktopId, position) {
        const menu = appMenuComponent.createObject(parentItem, { parent: parentItem, desktopId: desktopId });
        menu.launched.connect(launcher.close);
        menu.closed.connect(() => Qt.callLater(menu.destroy));
        menu.openAt(position);
    }
    Component {
        id: appMenuComponent
        AppMenu {}
    }

    function launchItem(index) {
        const item = items[index];
        if (!item)
            return;
        if (item.type === "folder") {
            openFolder = index;
        } else {
            AppsModel.launch(item.desktopId);
            close();
        }
    }

    // Enter: the first search result, or the selected icon.
    function activateCurrent() {
        if (searching) {
            if (results.count > 0) {
                AppsModel.launch(results.currentItem.desktopId);
                close();
            }
        } else if (selected >= 0) {
            launchItem(selected);
        }
    }

    // The Menu key or Shift+F10: the menu of the application Return would
    // start. In the grid the selected tile opens its own.
    signal selectionMenuRequested()
    function openCurrentMenu() {
        if (searching) {
            if (results.currentItem)
                results.currentItem.openMenu();
        } else if (openFolder < 0) {
            if (selected < 0)
                moveSelection(0);
            selectionMenuRequested();
        }
    }

    function showPage(page) {
        pages.currentIndex = Math.max(0, Math.min(pageCount - 1, page));
    }

    function moveSelection(step) {
        const next = Math.max(0, Math.min(items.length - 1, (selected < 0 ? pages.currentIndex * perPage : selected) + step));
        selected = next;
        if (fullScreen)
            showPage(Math.floor(next / perPage));
        else
            scroller.contentY = Math.max(0, Math.min(scroller.contentHeight - scroller.height,
                Math.floor(next / columns) * cellHeight - scroller.height / 2));
    }

    title: i18nc("@title:window", "Applications")
    panelBackground: !fullScreen
    coversScreen: fullScreen
    // Only the dock's bar stays free under the full-screen launcher: its
    // surface's space above the bar (magnified icons, names, thumbnails) is
    // left to the grid, which on a 768-pixel screen needs it; the dock does
    // not magnify while the launcher is open (ADR-0227).
    bottomReserve: fullScreen ? dockBottom : 0
    topStrip: fullScreen ? dockTop : 0
    leftReserve: fullScreen ? dockLeft : 0
    rightReserve: fullScreen ? dockRight : 0
    panelWidth: fullScreen ? screenWidth - leftReserve - rightReserve
        : Math.min(screenWidth - dockLeft - dockRight - Tokens.spacing.xxl * 2, sized(Tokens.size.launcherWidth))
    // The dock panel is as tall as its icons need, up to launcherHeight;
    // more icons scroll.
    panelHeight: fullScreen ? screenHeight - bottomReserve - topStrip : Math.min(screenHeight - dockBottom - dockTop - Tokens.spacing.xxl * 2, sized(Tokens.size.launcherHeight),
        sized(Tokens.size.fieldHeight) + Tokens.spacing.l * 3 + Math.max(2, Math.ceil(items.length / columns)) * cellHeight)
    // Above a bottom dock, centred on the icon; beside an upright one, level
    // with the icon as far as the screen allows.
    panelX: fullScreen ? leftReserve
        : dockEdge === "left" ? dockSpace + Tokens.spacing.l
        : dockEdge === "right" ? screenWidth - dockSpace - Tokens.spacing.l - panelWidth
        : Math.max(Tokens.spacing.l, Math.min(screenWidth - panelWidth - Tokens.spacing.l, dockIconX - panelWidth / 2))
    panelY: fullScreen ? topStrip
        : dockEdge === "bottom" ? screenHeight - dockSpace - Tokens.spacing.l - panelHeight
        : dockEdge === "top" ? dockSpace + Tokens.spacing.l
        : Math.max(Tokens.spacing.l, Math.min(screenHeight - panelHeight - Tokens.spacing.l, dockIconY - panelHeight / 2))
    // Both styles grow out of the launcher's dock icon and go back into it,
    // at the side of the dock that faces the screen.
    originX: dockEdge === "left" ? dockSpace : dockEdge === "right" ? screenWidth - dockSpace : dockIconX
    originY: dockEdge === "bottom" ? screenHeight - dockSpace : dockEdge === "top" ? dockSpace : dockIconY
    // Full screen the panel does not grow: the desktop recedes behind it
    // and the icons arrive in a cascade (7.3), on the glide spring.
    closedScale: fullScreen ? 1 : 0.2
    bornBlurred: !fullScreen
    motionPreset: fullScreen ? Motion.glide : Motion.snappy

    onOpenedChanged: {
        if (opened) {
            search.text = "";
            AppsModel.filterText = "";
            AppsModel.filterCategory = "";
            selected = -1;
            openFolder = -1;
            showPage(0);
            scroller.contentY = 0;
            search.forceActiveFocus();
        }
    }

    // Full screen: the wallpaper, blurred and dimmed, fades in while the
    // grid grows out of the dock icon. Blurred once on the image thread and
    // scaled up, so it costs the same with or without graphics acceleration;
    // the dock draws the same picture under itself (ADR-0176).
    backdrop: [
        // The whole screen's size, as in the dock, so both pictures match;
        // the surface clips what lies behind the dock.
        Image {
            visible: launcher.fullScreen
            // Aligned to the screen, also when the surface leaves a side
            // free for the dock.
            x: -launcher.surface.x
            y: -launcher.surface.y
            width: launcher.screenWidth
            height: launcher.screenHeight
            // The desktop recedes: what is behind settles from slightly
            // nearer to its place as it goes out of focus.
            scale: Motion.reduced ? 1 : 1 + (1 - Motion.recedeScale) * (1 - Math.min(1, Math.max(0, launcher.progress)))
            source: launcher.fullScreen ? Settings.blurredWallpaper(launcher.screenWidth, launcher.screenHeight, Tokens.dark, Tokens.blur.launcher) : ""
            sourceSize.width: launcher.screenWidth
            sourceSize.height: launcher.screenHeight
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            smooth: true
        },
        // Out of focus, not darkened (6.6): a veil of the theme's own
        // glass, so the names read on any wallpaper in both themes.
        Rectangle {
            visible: launcher.fullScreen
            anchors.fill: parent
            color: Qt.alpha(Tokens.glass.surface, Tokens.dark ? 0.50 : 0.42)
        }
    ]

    // Full screen: a tap on empty space closes the folder or the launcher;
    // a swipe there turns the page.
    Item {
        visible: launcher.fullScreen
        anchors.fill: parent
        TapHandler {
            onTapped: launcher.openFolder >= 0 ? launcher.openFolder = -1 : launcher.close()
        }
    }

    SearchField {
        id: search
        anchors.horizontalCenter: parent.horizontalCenter
        y: launcher.fullScreen ? Tokens.spacing.xxl * 2 : Tokens.spacing.l
        width: launcher.fullScreen ? sized(Tokens.size.launchpadSearchWidth) : Math.min(parent.width - Tokens.spacing.l * 2, sized(Tokens.size.launcherSearchWidth))
        large: launcher.fullScreen
        placeholderText: i18nc("@info:placeholder the launcher finds applications only", "Search apps")
        Accessible.name: i18nc("@info:whatsthis", "Search applications")
        onTextChanged: {
            AppsModel.filterText = text;
            results.currentIndex = 0;
        }
        Keys.onPressed: event => {
            if (event.key === Qt.Key_Menu || (event.key === Qt.Key_F10 && (event.modifiers & Qt.ShiftModifier))) {
                launcher.openCurrentMenu();
                event.accepted = true;
                return;
            }
            if (launcher.searching) {
                if (event.key === Qt.Key_Down || event.key === Qt.Key_Right) {
                    results.moveCurrentIndexRight();
                    event.accepted = true;
                } else if (event.key === Qt.Key_Up || event.key === Qt.Key_Left) {
                    results.moveCurrentIndexLeft();
                    event.accepted = true;
                }
                return;
            }
            switch (event.key) {
            case Qt.Key_Right: launcher.moveSelection(1); event.accepted = true; break;
            case Qt.Key_Left: launcher.moveSelection(-1); event.accepted = true; break;
            case Qt.Key_Down: launcher.moveSelection(launcher.columns); event.accepted = true; break;
            case Qt.Key_Up: launcher.moveSelection(-launcher.columns); event.accepted = true; break;
            case Qt.Key_PageDown: launcher.showPage(pages.currentIndex + 1); event.accepted = true; break;
            case Qt.Key_PageUp: launcher.showPage(pages.currentIndex - 1); event.accepted = true; break;
            }
        }
        Keys.onReturnPressed: launcher.activateCurrent()
        Keys.onEnterPressed: launcher.activateCurrent()
        Keys.onEscapePressed: {
            if (launcher.openFolder >= 0)
                launcher.openFolder = -1;
            else if (launcher.searching)
                text = "";
            else
                launcher.close();
        }
    }

    // The area the icons fill: under the search field, clear of the edges
    // (and, full screen, of the page dots and the dock), so no icon is cut.
    Item {
        id: area
        anchors.top: search.bottom
        anchors.topMargin: launcher.fullScreen ? Tokens.spacing.xxl * 2 : Tokens.spacing.l
        anchors.bottom: parent.bottom
        anchors.bottomMargin: launcher.fullScreen ? Math.max(0, launcher.dockBottom - launcher.bottomReserve) + Tokens.spacing.xxl * 2 : Tokens.spacing.l
        anchors.horizontalCenter: parent.horizontalCenter
        width: launcher.fullScreen ? Math.min(parent.width - Tokens.spacing.xxl * 4, sized(Tokens.size.launchpadCellWidth) * 7)
                                   : parent.width - Tokens.spacing.l * 2
    }

    // Full screen: pages.
    ListView {
        id: pages
        visible: launcher.fullScreen && !launcher.searching
        anchors.fill: area
        // Behind an open folder the grid fades almost away, so the folder's
        // own icons never mix with the ones under them.
        opacity: launcher.openFolder >= 0 ? 0.06 : 1
        Behavior on opacity {
            NumberAnimation {
                duration: Tokens.motion.fast
            }
        }
        orientation: ListView.Horizontal
        snapMode: ListView.SnapOneItem
        highlightRangeMode: ListView.StrictlyEnforceRange
        highlightMoveDuration: Tokens.motion.normal
        boundsBehavior: Flickable.StopAtBounds
        // Pages turn with the handlers below, not by flicking the view, so
        // dragging an icon is never taken for a page swipe.
        interactive: false
        clip: true
        model: launcher.fullScreen ? launcher.pageCount : 0
        Accessible.role: Accessible.List
        Accessible.name: i18nc("@info:whatsthis", "Applications")

        // A swipe that starts on empty space turns pages; one that starts on
        // an icon moves the icon.
        DragHandler {
            target: null
            yAxis.enabled: false
            onActiveChanged: if (!active && Math.abs(translation.x) > 80)
                launcher.showPage(pages.currentIndex + (translation.x < 0 ? 1 : -1))
        }

        // A mouse wheel or a two-finger scroll turns pages.
        WheelHandler {
            property real accumulated: 0
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            onWheel: event => {
                accumulated += event.angleDelta.y !== 0 ? event.angleDelta.y : event.angleDelta.x;
                if (Math.abs(accumulated) >= 120) {
                    launcher.showPage(pages.currentIndex + (accumulated < 0 ? 1 : -1));
                    accumulated = 0;
                }
            }
        }

        delegate: Item {
            id: page
            required property int index
            width: pages.width
            height: pages.height

            // Centred both ways on the page, each row on its own, so a last
            // row that is not full is centred under the others.
            readonly property var pageItems: launcher.items.slice(page.index * launcher.perPage, (page.index + 1) * launcher.perPage)
            Column {
                anchors.centerIn: parent
                Repeater {
                    model: Math.ceil(page.pageItems.length / launcher.columns)
                    delegate: Row {
                        id: tileRow
                        required property int index
                        anchors.horizontalCenter: parent.horizontalCenter
                        Repeater {
                            model: page.pageItems.slice(tileRow.index * launcher.columns, (tileRow.index + 1) * launcher.columns)
                            delegate: LaunchpadTile {
                                required property var modelData
                                required property int index
                                itemIndex: page.index * launcher.perPage + tileRow.index * launcher.columns + index
                                item: modelData
                                width: launcher.cellWidth
                                height: launcher.cellHeight
                                current: launcher.selected === itemIndex
                                onActivated: launcher.launchItem(itemIndex)
                            }
                        }
                    }
                }
            }
        }
    }

    // Dock panel: one grid that scrolls.
    Flickable {
        id: scroller
        visible: !launcher.fullScreen && !launcher.searching
        anchors.fill: area
        // Behind an open folder the grid fades almost away, so the folder's
        // own icons never mix with the ones under them.
        opacity: launcher.openFolder >= 0 ? 0.06 : 1
        Behavior on opacity {
            NumberAnimation {
                duration: Tokens.motion.fast
            }
        }
        clip: true
        contentWidth: width
        contentHeight: panelGrid.height
        boundsBehavior: Flickable.StopAtBounds
        // Scrolling only with the wheel, the scroll bar and the keys, so a
        // drag on an icon always moves the icon.
        interactive: false
        Accessible.role: Accessible.List
        Accessible.name: i18nc("@info:whatsthis", "Applications")
        QQC2.ScrollBar.vertical: QQC2.ScrollBar {}

        WheelHandler {
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            onWheel: event => {
                const delta = event.pixelDelta.y !== 0 ? event.pixelDelta.y : event.angleDelta.y / 2;
                scroller.contentY = Math.max(0, Math.min(scroller.contentHeight - scroller.height, scroller.contentY - delta));
            }
        }

        Grid {
            id: panelGrid
            x: Math.round((scroller.width - width) / 2)
            width: launcher.columns * launcher.cellWidth
            columns: launcher.columns
            Repeater {
                model: launcher.fullScreen ? [] : launcher.items
                delegate: LaunchpadTile {
                    required property var modelData
                    required property int index
                    itemIndex: index
                    item: modelData
                    width: launcher.cellWidth
                    height: launcher.cellHeight
                    current: launcher.selected === itemIndex
                    onActivated: launcher.launchItem(itemIndex)
                }
            }
        }
    }

    // Search results: every matching application, in one centred grid.
    GridView {
        id: results
        visible: launcher.searching
        anchors.top: area.top
        anchors.bottom: area.bottom
        anchors.horizontalCenter: area.horizontalCenter
        width: launcher.columns * launcher.cellWidth
        cellWidth: launcher.cellWidth
        cellHeight: launcher.cellHeight
        clip: true
        model: AppsModel
        keyNavigationEnabled: true
        Accessible.role: Accessible.List
        Accessible.name: i18nc("@info:whatsthis", "Search results")
        delegate: LauncherAppTile {
            required property var model
            name: model.name
            iconName: model.iconName
            desktopId: model.desktopId
            width: results.cellWidth
            height: results.cellHeight
            current: GridView.isCurrentItem
            onActivated: {
                AppsModel.launch(desktopId);
                launcher.close();
            }
        }
    }

    // Page dots.
    Row {
        id: dots
        visible: launcher.fullScreen && !launcher.searching && launcher.pageCount > 1
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: area.bottom
        anchors.topMargin: Tokens.spacing.l
        spacing: Tokens.spacing.m
        Repeater {
            model: launcher.pageCount
            delegate: Rectangle {
                required property int index
                width: 8
                height: 8
                radius: 4
                color: Tokens.color.text
                opacity: pages.currentIndex === index ? 0.95 : 0.35
                Accessible.role: Accessible.Button
                Accessible.name: i18nc("@action:button %1 is a page number", "Page %1", index + 1)
                TapHandler {
                    onTapped: launcher.showPage(index)
                }
            }
        }
    }

    // Edges: holding a dragged icon there turns the page (full screen) or
    // scrolls (dock panel).
    Repeater {
        model: [-1, 1]
        delegate: DropArea {
            required property int modelData
            readonly property bool vertical: !launcher.fullScreen
            x: vertical ? area.x : (modelData < 0 ? 0 : launcher.panelWidth - width)
            y: vertical ? (modelData < 0 ? area.y : area.y + area.height - height) : area.y
            width: vertical ? area.width : Tokens.spacing.xxl * 2
            height: vertical ? Tokens.spacing.xl : area.height
            keys: ["launchpad"]
            onEntered: flip.restart()
            onExited: flip.stop()
            Timer {
                id: flip
                interval: launcher.fullScreen ? 600 : 50
                repeat: true
                onTriggered: {
                    if (launcher.fullScreen) {
                        launcher.showPage(pages.currentIndex + modelData);
                    } else {
                        scroller.contentY = Math.max(0, Math.min(scroller.contentHeight - scroller.height, scroller.contentY + modelData * 12));
                    }
                }
            }
        }
    }

    // An open folder: its name (editable) and its applications. Dragging an
    // application out of it takes it out of the folder.
    Item {
        id: folderView
        anchors.fill: parent
        visible: launcher.openFolder >= 0 || shown > 0.01
        // The folder shown: kept while the panel goes away.
        property var folder: null
        readonly property var current: launcher.openFolder >= 0 ? launcher.items[launcher.openFolder] : null
        onCurrentChanged: if (current) folder = current
        property real shown: launcher.openFolder >= 0 ? 1 : 0
        Spring on shown {
            preset: Motion.snappy
        }

        // The icons behind an open folder, dimmed; a tap there closes the
        // folder and reaches nothing behind it.
        Rectangle {
            anchors.fill: parent
            radius: launcher.fullScreen ? 0 : launcher.panelRadius
            // The grid behind is faded already; nothing is darkened.
            color: "transparent"
            // Escape closes the folder for the keyboard and screen readers.
            Accessible.ignored: true
            TapHandler {
                gesturePolicy: TapHandler.WithinBounds
                onTapped: launcher.openFolder = -1
            }
        }

        DropArea {
            anchors.fill: parent
            keys: ["launchpad-folder"]
            onDropped: drop => {
                LaunchpadModel.takeOut(launcher.openFolder, drop.source.desktopId);
                launcher.openFolder = -1;
            }
        }

        // A pane of the same glass over the launcher's own picture, which
        // is out of focus already: the fill, the light of the edge and the
        // grain, with no line and no blur region of its own.
        Glass {
            id: folderPanel
            anchors.centerIn: parent
            width: Math.min(parent.width - Tokens.spacing.l * 2, folderGrid.columns * launcher.cellWidth + Tokens.spacing.xl * 2)
            height: Math.min(parent.height - Tokens.spacing.l * 2, folderName.height + folderGrid.height + Tokens.spacing.l * 2 + Tokens.spacing.s)
            radius: launcher.fullScreen ? Tokens.radius.xxl : Tokens.radius.panel
            fill: Qt.alpha(Tokens.glass.surface, launcher.fullScreen ? 0.94 : 1)
            // Born from the folder's place: it grows a little and sharpens.
            scale: 0.92 + 0.08 * folderView.shown
            opacity: Math.min(1, folderView.shown / Motion.bornOpaqueAt)
            // Taps inside the panel do not close the folder.
            TapHandler {
                gesturePolicy: TapHandler.WithinBounds
            }

            QQC2.TextField {
                id: folderName
                anchors.top: parent.top
                anchors.topMargin: Tokens.spacing.l
                anchors.horizontalCenter: parent.horizontalCenter
                width: Math.min(parent.width - Tokens.spacing.xxl * 2, 320)
                horizontalAlignment: Text.AlignHCenter
                text: folderView.folder ? folderView.folder.name : ""
                background: null
                color: Tokens.color.text
                font.family: Tokens.font.displayFamily
                font.pixelSize: Tokens.font.title
                font.weight: Tokens.font.semibold
                Accessible.name: i18nc("@info:whatsthis", "Folder name")
                onEditingFinished: LaunchpadModel.renameFolder(launcher.openFolder, text)
            }

            Grid {
                id: folderGrid
                anchors.top: folderName.bottom
                anchors.topMargin: Tokens.spacing.s
                anchors.horizontalCenter: parent.horizontalCenter
                columns: Math.max(1, Math.min(Math.floor((folderView.width - Tokens.spacing.xxl * 2) / launcher.cellWidth),
                                              4, folderView.folder ? folderView.folder.apps.length : 1))
                Repeater {
                    model: folderView.folder ? folderView.folder.apps : []
                    delegate: LauncherAppTile {
                        id: folderTile
                        required property var modelData
                        name: modelData.name
                        iconName: modelData.iconName
                        desktopId: modelData.desktopId
                        width: launcher.cellWidth
                        height: launcher.cellHeight
                        onActivated: {
                            AppsModel.launch(desktopId);
                            launcher.close();
                        }
                        Drag.active: folderDrag.active
                        Drag.keys: ["launchpad-folder"]
                        Drag.source: folderTile
                        Drag.hotSpot.x: width / 2
                        Drag.hotSpot.y: height / 2
                        DragHandler {
                            id: folderDrag
                            onActiveChanged: if (!active) {
                                // Out of the panel: out of the folder.
                                const outside = !folderPanel.contains(folderPanel.mapFromItem(folderTile, folderTile.width / 2, folderTile.height / 2));
                                if (outside)
                                    folderTile.Drag.drop();
                                folderTile.x = 0;
                                folderTile.y = 0;
                            }
                        }
                    }
                }
            }
        }
    }

    // An application in search results and folders: the icon and its name
    // at the launcher's sizes.
    component LauncherAppTile: Item {
        id: appTile

        property string name: ""
        property string iconName: ""
        property string desktopId: ""
        property bool current: false
        signal activated()

        Accessible.role: Accessible.Button
        Accessible.name: name
        Accessible.onPressAction: activated()

        HoverHandler {
            id: appHover
        }
        TapHandler {
            gesturePolicy: TapHandler.WithinBounds
            onTapped: appTile.activated()
        }
        // Made when it opens (AppTile.qml, ADR-0416).
        function openMenu(position) {
            if (appTile.desktopId.length > 0)
                launcher.openAppMenu(appTile, appTile.desktopId, position);
        }
        TapHandler {
            acceptedButtons: Qt.RightButton
            onTapped: eventPoint => appTile.openMenu(eventPoint.position)
        }
        Rectangle {
            anchors.fill: parent
            anchors.margins: Tokens.spacing.xs
            radius: Tokens.radius.l
            color: appTile.current ? Tokens.color.selectionTint : (appHover.hovered ? Tokens.color.controlHover : "transparent")
        }
        TileFace {
            anchors.fill: parent
            name: appTile.name
            iconName: appTile.iconName
        }
    }

    // Icon (or folder preview) and label, sized by the launcher style.
    component TileFace: Item {
        id: face

        property string name: ""
        property string iconName: ""
        property var folderApps: null

        // Loaded asynchronously from the start of the shell, so the first
        // open does not decode dozens of icons on the main thread (ADR-0172).
        AsyncIcon {
            id: faceIcon
            visible: !face.folderApps
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: parent.top
            anchors.topMargin: Tokens.spacing.l
            width: launcher.iconSize
            source: face.iconName
            appIcon: true
        }

        // A folder: a rounded square in the same size as an application's
        // icon, with up to nine small application icons in it.
        Item {
            id: folderFace
            visible: !!face.folderApps
            anchors.fill: faceIcon
            readonly property real tileSize: Math.round(launcher.iconSize * 0.8)

            // A superellipse of exponent 5 is a rounded square whose radius
            // is 22 % of its side (as the dock's buttons draw it).
            Rectangle {
                anchors.centerIn: parent
                width: folderFace.tileSize
                height: width
                radius: Math.round(width * 0.22)
                color: Tokens.color.controlHover
            }
            Grid {
                anchors.centerIn: parent
                columns: 3
                spacing: Math.round(launcher.iconSize * 0.04)
                Repeater {
                    model: face.folderApps ? face.folderApps.slice(0, 9) : []
                    delegate: AsyncIcon {
                        required property var modelData
                        width: Math.round(launcher.iconSize * 0.22)
                        source: modelData.iconName
                        appIcon: true
                    }
                }
            }
        }

        Text {
            anchors.top: faceIcon.bottom
            anchors.topMargin: Tokens.spacing.s
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: Tokens.spacing.xs
            anchors.rightMargin: Tokens.spacing.xs
            horizontalAlignment: Text.AlignHCenter
            text: face.name
            textFormat: Text.PlainText
            elide: Text.ElideRight
            maximumLineCount: 2
            wrapMode: Text.Wrap
            color: Tokens.color.text
            font.family: Tokens.font.family
            font.pixelSize: launcher.labelSize
            style: launcher.fullScreen ? Text.Raised : Text.Normal
            styleColor: Tokens.dark ? ImageTokens.textShadow : "transparent"
            font.weight: Tokens.font.medium
        }
    }

    // One cell of the arrangement: an application or a folder. Drag to move
    // it; drop it in the middle of another cell to make or fill a folder,
    // or near its edge to move it there.
    component LaunchpadTile: Item {
        id: tile

        property var item: ({})
        property int itemIndex: -1
        property bool current: false
        readonly property bool isFolder: item.type === "folder"
        signal activated()

        // The cascade (7.3): row by row, each a few milliseconds after the
        // one above, from slightly blurred and lower to sharp in place;
        // closing, the reverse and faster, the bottom row first.
        readonly property int row: Math.floor((itemIndex % launcher.perPage) / launcher.columns)
        property real shown: 0
        Spring on shown {
            id: shownSpring
            preset: launcher.opened ? Motion.glide : Motion.snappy
            reduced: Spring.Fade
        }
        Timer {
            id: cascade
            onTriggered: tile.shown = launcher.opened ? 1 : 0
        }
        Connections {
            target: launcher
            function onOpenedChanged() {
                cascade.interval = launcher.opened ? 1 + tile.row * Motion.cascade
                                                   : 1 + (launcher.rows - 1 - tile.row) * Motion.cascade / 2;
                cascade.restart();
            }
            function onSelectionMenuRequested() {
                if (tile.current && !tile.isFolder && tile.item.desktopId)
                    launcher.openAppMenu(tile, tile.item.desktopId);
            }
        }
        Component.onCompleted: shownSpring.jump(launcher.opened ? 1 : 0)
        readonly property real haze: Motion.reduced || !Appearance.hardwareGraphics ? 0 : 8 * Math.max(0, 1 - shown)
        opacity: Math.min(1, Math.max(0, shown) / 0.5)
        transform: Translate {
            y: Motion.reduced ? 0 : (1 - tile.shown) * Tokens.spacing.xl
        }
        layer.enabled: haze > 0.2
        layer.effect: MultiEffect {
            blurEnabled: true
            blurMax: 16
            blur: tile.haze / 16
            autoPaddingEnabled: true
        }

        Accessible.role: Accessible.Button
        Accessible.name: isFolder ? i18nc("@info:whatsthis %1 is a folder name", "Folder %1", item.name) : (item.name || "")
        Accessible.onPressAction: activated()

        DropArea {
            anchors.fill: parent
            keys: ["launchpad"]
            onDropped: drop => {
                const from = drop.source.itemIndex;
                if (from === tile.itemIndex)
                    return;
                const centre = Math.abs(drop.x - width / 2) < width * 0.25 && Math.abs(drop.y - height / 2) < height * 0.3;
                if (centre)
                    LaunchpadModel.merge(from, tile.itemIndex);
                else
                    LaunchpadModel.move(from, tile.itemIndex);
            }

            Rectangle {
                anchors.fill: parent
                anchors.margins: Tokens.spacing.xs
                radius: Tokens.radius.l
                color: parent.containsDrag ? Tokens.color.controlHover : "transparent"
            }
        }

        Item {
            id: body
            width: tile.width
            height: tile.height

            Drag.active: drag.active
            Drag.keys: ["launchpad"]
            Drag.source: tile
            Drag.hotSpot.x: width / 2
            Drag.hotSpot.y: height / 2

            states: State {
                when: drag.active
                ParentChange {
                    target: body
                    parent: launcher.contentItem
                }
            }

            DragHandler {
                id: drag
                onActiveChanged: if (!active) {
                    // Let go over the dock: pinned there. Elsewhere: moved
                    // in the grid or into a folder.
                    const point = drag.centroid.scenePosition;
                    const screenX = point.x + launcher.surface.x;
                    const screenY = point.y + launcher.surface.y;
                    const overDock = launcher.dockEdge === "left" ? screenX < launcher.dockSpace
                        : launcher.dockEdge === "right" ? screenX > launcher.screenWidth - launcher.dockSpace
                        : launcher.dockEdge === "top" ? screenY < launcher.dockSpace
                        : screenY > launcher.screenHeight - launcher.dockSpace;
                    if (!tile.isFolder && tile.item.desktopId && overDock) {
                        launcher.pinRequested(tile.item.desktopId, screenX, screenY);
                    } else {
                        body.Drag.drop();
                    }
                    body.x = 0;
                    body.y = 0;
                }
            }
            HoverHandler {
                id: hover
            }
            // Exclusive, so the background's tap (close) does not fire too;
            // the drag can still take over.
            TapHandler {
                gesturePolicy: TapHandler.WithinBounds
                onTapped: tile.activated()
            }
            // Made when it opens (AppTile.qml, ADR-0416).
            TapHandler {
                acceptedButtons: Qt.RightButton
                onTapped: eventPoint => {
                    if (!tile.isFolder && tile.item.desktopId)
                        launcher.openAppMenu(tile, tile.item.desktopId, tile.mapFromItem(body, eventPoint.position));
                }
            }

            Rectangle {
                anchors.fill: parent
                anchors.margins: Tokens.spacing.xs
                radius: Tokens.radius.l
                color: tile.current ? Tokens.color.selectionTint : (hover.hovered && !drag.active ? Tokens.color.controlHover : "transparent")
            }

            TileFace {
                anchors.fill: parent
                name: tile.item.name || ""
                iconName: tile.item.iconName || ""
                folderApps: tile.isFolder ? tile.item.apps : null
            }
        }
    }
}
