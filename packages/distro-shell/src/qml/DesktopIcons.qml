/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick

import org.kde.draganddrop as DragDrop

import org.@DISTRO_ID@.design

import ShellPrivate

// The icons on the desktop (ADR-0221): the files of the Desktop folder and,
// as the user chose (DesktopPrefs), Home, the drives and the Trash. They are
// handled as in Files. A click selects an icon, Ctrl adds or takes away, Shift
// selects up to it, a drag on empty space selects with a rubber band; a double
// click or Return opens; F2 renames and Delete moves to the Trash; the arrow
// keys, Home, End and typing a name go from icon to icon. The right click
// reaches the desktop through the widget layer above, which calls openMenuAt.
//
// Dragged icons change place, one or many, and can be let go in any window.
// Files dragged from another window onto the Trash, a folder, a drive or an
// application that opens them are taken by that icon, which highlights and
// says what letting go does; anywhere else they go into the Desktop folder,
// at that place (Shift moves, Ctrl copies, as in Files).
FocusScope {
    id: desktop

    // The screen the icons are on, and its name, under which their places
    // are kept.
    property var targetScreen: null
    property string screenName: ""
    // What the taskbar takes from each side of this screen (Wallpaper.qml).
    property real topReserve: 0
    property real bottomReserve: 0
    property real leftReserve: 0
    property real rightReserve: 0

    // The menu of the empty desktop, asked for from the keyboard.
    signal desktopMenuRequested(real x, real y)

    readonly property int iconPixels: DesktopPrefs.iconSize === "small" ? Tokens.size.iconLarge
        : DesktopPrefs.iconSize === "large" ? Tokens.size.appGridIcon + Tokens.spacing.xl : Tokens.size.dockIcon
    readonly property int pictureSize: iconPixels + Tokens.spacing.s
    readonly property int cellWidth: Math.max(Tokens.size.appGridCell - Tokens.spacing.ml, pictureSize + Tokens.spacing.xl)
    // The picture, two lines of the name and the room between rows.
    readonly property int cellHeight: Tokens.spacing.xs + pictureSize + Tokens.spacing.xxs + Math.ceil(nameMetrics.height) * 2 + Tokens.spacing.m
    readonly property int edge: Tokens.spacing.l

    // The selected icons, by id; the one the keys start from, and the one a
    // Shift selection starts at.
    property var selected: ({})
    property string currentId: ""
    property string anchorId: ""
    property bool keyboardUsed: false
    // The icon being renamed, and its field.
    property string renamingId: ""
    property Item editor: null
    // A file another part of the desktop made, selected once it is listed.
    property url pendingSelect
    // The icon a drag of the desktop's icons was started on, and where on it.
    property string dragAnchor: ""
    property point dragOffset: Qt.point(0, 0)
    // The icon files are held over, and what letting go does.
    property string dropId: ""
    property string dropText: ""
    // The letters typed to find an icon.
    property string typed: ""

    // Columns are counted from the side the icons start from.
    readonly property bool fromLeft: DesktopPrefs.alignment === "left"
    function cellX(column) {
        return fromLeft ? leftReserve + edge + column * cellWidth : width - rightReserve - edge - (column + 1) * cellWidth;
    }
    function cellY(row) {
        return topReserve + edge + row * cellHeight;
    }
    // The cell nearest to an icon whose top left corner is at (left, top).
    function cellAt(left, top) {
        const column = Math.round((fromLeft ? left - leftReserve - edge : width - rightReserve - edge - cellWidth - left) / cellWidth);
        return Qt.point(Math.max(0, Math.min(desktopModel.columns - 1, column)),
                        Math.max(0, Math.min(desktopModel.rows - 1, Math.round((top - topReserve - edge) / cellHeight))));
    }
    // The icon under a point of this surface, or null.
    function iconAt(x, y) {
        for (let i = 0; i < icons.count; ++i) {
            const icon = icons.itemAt(i);
            if (icon && icon.covers(x, y)) {
                return icon;
            }
        }
        return null;
    }
    function iconFor(id) {
        for (let i = 0; i < icons.count; ++i) {
            const icon = icons.itemAt(i);
            if (icon && icon.entryId === id) {
                return icon;
            }
        }
        return null;
    }

    // The selected ids, in the order the icons are read on the screen.
    function selectedIds() {
        return desktopModel.orderedIds().filter(id => selected[id] === true);
    }
    function selectionOf(ids) {
        const next = {};
        for (const id of ids) {
            next[id] = true;
        }
        return next;
    }
    function selectOnly(id) {
        selected = selectionOf([id]);
        currentId = id;
        anchorId = id;
    }
    function toggle(id) {
        const next = Object.assign({}, selected);
        if (next[id]) {
            delete next[id];
        } else {
            next[id] = true;
        }
        selected = next;
        currentId = id;
        anchorId = id;
    }
    function selectUpTo(id) {
        const start = anchorId.length > 0 ? anchorId : currentId.length > 0 ? currentId : id;
        selected = selectionOf(desktopModel.idsBetween(start, id));
        anchorId = start;
        currentId = id;
    }

    // A press on an icon. What is left to do if no drag follows is returned
    // (release): pressing a selected icon keeps the others selected, so that
    // they can be dragged together.
    function press(id, modifiers) {
        takeFocus();
        keyboardUsed = false;
        if (modifiers & (Qt.ControlModifier | Qt.MetaModifier)) {
            return "toggle";
        }
        if (modifiers & Qt.ShiftModifier) {
            selectUpTo(id);
            return "";
        }
        if (selected[id] === true) {
            currentId = id;
            return "only";
        }
        selectOnly(id);
        return "";
    }
    function release(id, pending) {
        if (pending === "toggle") {
            toggle(id);
        } else if (pending === "only") {
            selectOnly(id);
        }
    }
    // The keyboard comes to the desktop, which ends a rename.
    function takeFocus() {
        if (editor && renamingId.length > 0) {
            editor.commit(false);
        }
        forceActiveFocus();
    }

    // at: the point of the icon the pointer holds.
    function dragFrom(icon, source, at) {
        if (selected[icon.entryId] !== true) {
            selected = selectionOf(selectedIds().concat([icon.entryId]));
        }
        const ids = selectedIds();
        dragAnchor = icon.entryId;
        dragOffset = at;
        const hotSpot = Qt.point(at.x - (icon.width - iconPixels) / 2, at.y - source.y - (source.height - iconPixels) / 2);
        DesktopFiles.startDrag(source, ids, desktopModel.fileUrls(ids), icon.iconName, hotSpot, iconPixels);
    }

    function openIds(ids) {
        if (ids.length > 0) {
            desktopModel.open(ids);
        }
    }
    function renameLength(id) {
        return desktopModel.renameSelectionLength(id);
    }
    function beginRename(id) {
        const entry = desktopModel.entry(id);
        if (entry.canRename !== true) {
            return;
        }
        selectOnly(id);
        // A window of the shell gets the keyboard when it asks for it.
        forceActiveFocus();
        renamingId = id;
    }
    function finishRename(id, text, apply, byKeys) {
        const entry = desktopModel.entry(id);
        renamingId = "";
        editor = null;
        if (apply && entry.url !== undefined) {
            DesktopFiles.rename(entry.url, text.replace(/[\r\n]+/g, ""));
        }
        if (byKeys) {
            keyboardUsed = true;
            forceActiveFocus();
        }
    }
    // Moves the files among these icons to the Trash; Home, the drives and
    // the Trash itself stay.
    function trashIds(ids) {
        const files = desktopModel.fileUrls(ids);
        if (files.length > 0) {
            DesktopFiles.trash(files);
        }
    }

    // The menu of the selected icons: what applies to all of them.
    function menuRows(ids) {
        const first = desktopModel.entry(ids[0]);
        const one = ids.length === 1;
        const rows = [{ text: i18nc("@action:inmenu", "Open"), iconName: "document-open-symbolic", run: () => openIds(ids) }];
        if (one && first.canRename === true) {
            rows.push({
                text: i18nc("@action:inmenu", "Rename"),
                iconName: "document-edit-symbolic",
                hint: i18nc("@info:shortcut the F2 key", "F2"),
                // Once the menu has gone, so the field gets the keyboard.
                run: () => Qt.callLater(desktop.beginRename, ids[0])
            });
        }
        if (one && first.kind === "trash") {
            rows.push({ kind: "separator" }, {
                text: i18nc("@action:inmenu opens a question before the Trash is emptied", "Empty Trash…"),
                iconName: "edit-delete-symbolic",
                enabled: !desktopModel.trashEmpty,
                run: () => windows.trashQuestion.ask(desktop.targetScreen)
            });
        }
        if (desktopModel.fileUrls(ids).length === ids.length) {
            rows.push({ kind: "separator" }, {
                text: i18nc("@action:inmenu", "Move to Trash"),
                iconName: "user-trash-symbolic",
                hint: i18nc("@info:shortcut the Delete key", "Del"),
                run: () => trashIds(ids)
            });
        }
        return rows;
    }
    function openIconMenu(id, x, y) {
        if (selected[id] !== true) {
            selectOnly(id);
        } else {
            currentId = id;
        }
        windows.menu.openAtPoint(targetScreen, x, y, menuRows(selectedIds()));
    }
    // A right click of the layer above, at (x, y): true when it was on an
    // icon, whose menu then opens.
    function openMenuAt(x, y) {
        const icon = iconAt(x, y);
        if (!icon) {
            selected = {};
            return false;
        }
        takeFocus();
        keyboardUsed = false;
        openIconMenu(icon.entryId, x, y);
        return true;
    }
    function openMenuFromKeys() {
        const ids = selectedIds();
        if (ids.length === 0) {
            desktopMenuRequested(width / 2, height / 2);
            return;
        }
        const id = selected[currentId] === true ? currentId : ids[0];
        const icon = iconFor(id);
        if (icon) {
            openIconMenu(id, icon.x + icon.width / 2, icon.y + icon.height / 2);
        }
    }

    function goTo(key, modifiers) {
        const order = desktopModel.orderedIds();
        if (order.length === 0) {
            return;
        }
        let next = "";
        if (key === Qt.Key_Home) {
            next = order[0];
        } else if (key === Qt.Key_End) {
            next = order[order.length - 1];
        } else if (order.indexOf(currentId) < 0) {
            next = order[0];
        } else if (!keyboardUsed && selectedIds().length === 0) {
            next = currentId;
        } else {
            // The model's columns go leftwards: mirrored when they start
            // from the left.
            const mirrored = !fromLeft ? key : key === Qt.Key_Left ? Qt.Key_Right : key === Qt.Key_Right ? Qt.Key_Left : key;
            next = desktopModel.neighbourOf(currentId, mirrored);
        }
        keyboardUsed = true;
        if (next.length === 0) {
            return;
        }
        if (modifiers & Qt.ShiftModifier) {
            selectUpTo(next);
        } else if (modifiers & (Qt.ControlModifier | Qt.MetaModifier)) {
            currentId = next;
        } else {
            selectOnly(next);
        }
    }
    function typeToFind(letter) {
        typed += letter;
        typingTimer.restart();
        const id = desktopModel.idStartingWith(typed, currentId);
        if (id.length > 0) {
            keyboardUsed = true;
            selectOnly(id);
        }
    }

    // Forgets what refers to icons that are gone.
    function forgetGone() {
        const present = selectionOf(desktopModel.orderedIds());
        const next = {};
        for (const id in selected) {
            if (present[id]) {
                next[id] = true;
            }
        }
        selected = next;
        if (!present[currentId]) {
            currentId = "";
        }
        if (!present[anchorId]) {
            anchorId = "";
        }
        if (!present[renamingId]) {
            renamingId = "";
        }
    }
    function selectPending() {
        if (pendingSelect.toString().length === 0) {
            return;
        }
        const id = desktopModel.idForUrl(pendingSelect);
        if (id.length > 0) {
            pendingSelect = "";
            selectOnly(id);
            keyboardUsed = true;
            forceActiveFocus();
        }
    }

    // The files a drag brings from this computer, as addresses.
    function filePaths(event) {
        const urls = event.mimeData.urls;
        const paths = [];
        for (let i = 0; i < urls.length; ++i) {
            const text = urls[i].toString();
            if (text.startsWith("file:")) {
                paths.push(text);
            }
        }
        return paths;
    }
    // What letting a drag go here would do, or null. Shift and Ctrl choose
    // between moving and copying; the keys held down now are asked too,
    // because a drag from another window does not always carry them.
    function dropPlan(event) {
        const own = DesktopFiles.draggedIds.length > 0;
        const paths = own ? DesktopFiles.draggedPaths : filePaths(event);
        if (!own && paths.length === 0) {
            return null;
        }
        const modifiers = event.modifiers | SessionControl.activeModifiers();
        const icon = iconAt(event.x, event.y);
        if (icon && paths.length > 0 && !(own && DesktopFiles.draggedIds.indexOf(icon.entryId) >= 0)) {
            const entry = desktopModel.entry(icon.entryId);
            const url = entry.url.toString();
            // An application is asked about through its own entry; a plain
            // file takes nothing. An icon never takes its own file.
            const target = entry.kind === "app" ? entry.applicationPath : url;
            if (paths.indexOf(url) < 0) {
                const action = DesktopFiles.dropAction(entry.kind, target, paths, modifiers);
                if (action.length > 0) {
                    return { action: action, id: icon.entryId, target: target, paths: paths,
                             label: DesktopFiles.dropLabel(entry.kind, entry.name, target, paths, modifiers) };
                }
            }
        }
        if (own) {
            return { action: "place", id: "", paths: paths };
        }
        const folder = desktopModel.desktopUrl.toString();
        const action = DesktopFiles.dropAction("desktop", folder, paths, modifiers);
        if (action.length > 0) {
            return { action: action, id: "", target: folder, paths: paths };
        }
        // Files of the desktop, dragged back from a Files window that shows
        // its folder: they only change place.
        if (paths.every(path => desktopModel.idForUrl(path).length > 0)) {
            return { action: "place", id: "", paths: paths };
        }
        return null;
    }
    function qtAction(action) {
        return action === "copy" ? Qt.CopyAction : action === "link" || action === "open" ? Qt.LinkAction : Qt.MoveAction;
    }
    function dragLeft() {
        dropId = "";
        dropText = "";
    }
    function dragOver(event) {
        const plan = dropPlan(event);
        dropText = plan && plan.label ? plan.label : "";
        dropId = plan ? plan.id : "";
        const own = DesktopFiles.draggedIds.length > 0;
        event.accept(!plan ? Qt.IgnoreAction : plan.action === "place" ? (own ? Qt.MoveAction : Qt.CopyAction) : qtAction(plan.action));
    }
    function dropped(event) {
        const plan = dropPlan(event);
        dragLeft();
        if (!plan) {
            event.accept(Qt.IgnoreAction);
            return;
        }
        const own = DesktopFiles.draggedIds.length > 0;
        // The pointer holds a dragged icon where it took it, and files from
        // elsewhere by the middle of their picture.
        const hold = own ? dragOffset : Qt.point(cellWidth / 2, pictureSize / 2);
        const cell = cellAt(event.x - hold.x, event.y - hold.y);
        if (plan.action === "place") {
            const ids = own ? DesktopFiles.draggedIds : plan.paths.map(path => desktopModel.idForUrl(path));
            desktopModel.move(own ? dragAnchor : ids[0], ids, cell.x, cell.y);
            // Nothing is asked of the window the files came from.
            event.accept(own ? Qt.MoveAction : Qt.CopyAction);
            return;
        }
        if (plan.action === "trash") {
            DesktopFiles.trash(plan.paths);
        } else if (plan.action === "open") {
            DesktopFiles.openWith(plan.target, plan.paths);
        } else {
            if (plan.id.length === 0) {
                desktopModel.expectFiles(plan.paths, cell.x, cell.y);
            }
            DesktopFiles.carry(plan.action, plan.paths, plan.target);
        }
        event.accept(qtAction(plan.action));
    }

    activeFocusOnTab: true
    Accessible.role: Accessible.List
    Accessible.name: i18nc("@info:whatsthis accessible name", "Desktop")
    Accessible.description: i18nc("@info:whatsthis accessible description",
                                  "Use the arrow keys to go from icon to icon. Press the Menu key or Shift+F10 for a menu.")

    onActiveFocusChanged: {
        if (activeFocus && currentId.length === 0) {
            const order = desktopModel.orderedIds();
            currentId = order.length > 0 ? order[0] : "";
        }
    }

    Keys.onPressed: event => {
        // The keys belong to the name while one is edited.
        if (renamingId.length > 0) {
            return;
        }
        const primary = (event.modifiers & (Qt.ControlModifier | Qt.MetaModifier)) !== 0;
        const shift = (event.modifiers & Qt.ShiftModifier) !== 0;
        let handled = true;
        switch (event.key) {
        case Qt.Key_Return:
        case Qt.Key_Enter:
            openIds(selectedIds());
            break;
        case Qt.Key_Escape:
            handled = selectedIds().length > 0;
            selected = {};
            break;
        case Qt.Key_F2:
            if (selectedIds().length > 0) {
                beginRename(selected[currentId] === true ? currentId : selectedIds()[0]);
            }
            break;
        case Qt.Key_Delete:
            // To the Trash only: nothing is deleted for good from here.
            handled = !shift;
            if (handled) {
                trashIds(selectedIds());
            }
            break;
        case Qt.Key_Backspace:
            handled = primary;
            if (primary) {
                trashIds(selectedIds());
            }
            break;
        case Qt.Key_Menu:
            openMenuFromKeys();
            break;
        case Qt.Key_F10:
            handled = shift;
            if (shift) {
                openMenuFromKeys();
            }
            break;
        case Qt.Key_Left:
        case Qt.Key_Right:
        case Qt.Key_Up:
        case Qt.Key_Down:
        case Qt.Key_Home:
        case Qt.Key_End:
            goTo(event.key, event.modifiers);
            break;
        default:
            if (primary && event.key === Qt.Key_A) {
                selected = selectionOf(desktopModel.orderedIds());
            } else if (primary && event.key === Qt.Key_V) {
                DesktopActions.paste();
            } else if (primary && event.key === Qt.Key_Z && DesktopFiles.canUndo) {
                DesktopFiles.undo();
            } else if (event.key === Qt.Key_Space && currentId.length > 0 && typed.length === 0) {
                if (primary) {
                    toggle(currentId);
                } else if (selected[currentId] !== true) {
                    selectOnly(currentId);
                }
            } else if (!primary && !(event.modifiers & Qt.AltModifier) && event.text.length === 1 && event.text >= " ") {
                typeToFind(event.text);
            } else {
                handled = false;
            }
        }
        event.accepted = handled;
    }

    // Ctrl+Z also while the desktop has the keyboard through its window
    // rather than the icons (after a drop the file manager usually has it).
    Shortcut {
        sequences: ["Ctrl+Z", "Meta+Z"]
        context: Qt.WindowShortcut
        enabled: DesktopFiles.canUndo && desktop.renamingId.length === 0
        onActivated: DesktopFiles.undo()
    }

    Timer {
        id: typingTimer
        interval: 1000
        onTriggered: desktop.typed = ""
    }

    FontMetrics {
        id: nameMetrics
        font.family: Tokens.font.family
        font.pixelSize: Tokens.font.footnote
    }

    DesktopModel {
        id: desktopModel
        // 0 until the surface has its size.
        rows: desktop.height > 0 ? Math.max(1, Math.floor((desktop.height - desktop.topReserve - desktop.bottomReserve - desktop.edge * 2) / desktop.cellHeight)) : 0
        columns: desktop.width > 0 ? Math.max(1, Math.floor((desktop.width - desktop.leftReserve - desktop.rightReserve - desktop.edge * 2) / desktop.cellWidth)) : 0
        screenName: desktop.screenName
        showIcons: DesktopPrefs.showIcons
        showTrash: DesktopPrefs.showTrash
        showHome: DesktopPrefs.showHome
        showDrives: DesktopPrefs.showDrives
        sortBy: DesktopPrefs.sortBy

        onEntriesChanged: {
            desktop.forgetGone();
            desktop.selectPending();
        }
        onIdChanged: (from, to) => {
            if (desktop.selected[from] === true) {
                const next = Object.assign({}, desktop.selected);
                delete next[from];
                next[to] = true;
                desktop.selected = next;
            }
            if (desktop.currentId === from) {
                desktop.currentId = to;
            }
            if (desktop.anchorId === from) {
                desktop.anchorId = to;
            }
        }
        // As the Start menu starts it: by its id, with the graphics card the
        // user chose for it; by its file when the id is not known.
        onLaunchRequested: (applicationId, applicationPath) => {
            if (!AppsModel.launch(applicationId) && !AppsModel.launch(applicationPath)) {
                DesktopFiles.reportFailure(i18nc("@title:window of a notification", "The application did not start"),
                                           i18nc("@info why an application did not start",
                                                 "It may have been removed. Install it again from the Store, or move this icon to the Trash."));
            }
        }
        onFailed: (title, message) => DesktopFiles.reportFailure(title, message)
    }

    // "Sort by", from the menu or from Settings.
    Connections {
        target: DesktopPrefs
        function onArrangeRequested() {
            desktopModel.arrange();
        }
    }

    // A change this shell made: the Trash turns from empty to full at once.
    Connections {
        target: DesktopFiles
        function onChanged() {
            desktopModel.refresh();
        }
        function onRenaming(from, to) {
            desktopModel.expectRename(from, to);
        }
        function onDragFinished() {
            desktop.dragLeft();
        }
    }

    // A folder, text file or pasted file the desktop menu made.
    Connections {
        target: DesktopActions
        function onCreated(url) {
            desktop.pendingSelect = url;
            desktop.selectPending();
        }
    }

    // Empty space: a click clears the selection and, while the desktop is
    // shown, brings the windows back (Block 1 item 13); a drag draws the
    // band, which adds to the selection with Shift and turns it round with
    // Ctrl. A press on an icon only acts on the icon.
    MouseArea {
        id: band

        property point start
        property rect area: Qt.rect(0, 0, 0, 0)
        property bool dragged: false
        property var before: ({})
        property bool turns: false

        anchors.fill: parent
        acceptedButtons: Qt.LeftButton
        preventStealing: true
        onPressed: mouse => {
            desktop.takeFocus();
            desktop.keyboardUsed = false;
            start = Qt.point(mouse.x, mouse.y);
            area = Qt.rect(mouse.x, mouse.y, 0, 0);
            dragged = false;
            turns = (mouse.modifiers & (Qt.ControlModifier | Qt.MetaModifier)) !== 0;
            if (!turns && !(mouse.modifiers & Qt.ShiftModifier)) {
                desktop.selected = {};
            }
            before = desktop.selected;
        }
        onPositionChanged: mouse => {
            if (!dragged && Math.abs(mouse.x - start.x) < Qt.styleHints.startDragDistance
                    && Math.abs(mouse.y - start.y) < Qt.styleHints.startDragDistance) {
                return;
            }
            dragged = true;
            area = Qt.rect(Math.min(start.x, mouse.x), Math.min(start.y, mouse.y), Math.abs(mouse.x - start.x), Math.abs(mouse.y - start.y));
            const next = Object.assign({}, before);
            for (let i = 0; i < icons.count; ++i) {
                const icon = icons.itemAt(i);
                if (icon && icon.touches(area)) {
                    if (turns && next[icon.entryId]) {
                        delete next[icon.entryId];
                    } else {
                        next[icon.entryId] = true;
                    }
                    desktop.currentId = icon.entryId;
                    desktop.anchorId = icon.entryId;
                }
            }
            desktop.selected = next;
        }
        onReleased: area = Qt.rect(0, 0, 0, 0)
        onCanceled: area = Qt.rect(0, 0, 0, 0)
        onClicked: {
            if (!dragged) {
                ShowDesktop.restore();
            }
        }
    }

    Rectangle {
        x: band.area.x
        y: band.area.y
        width: band.area.width
        height: band.area.height
        visible: band.pressed && width > 0 && height > 0
        radius: Tokens.radius.s
        color: Qt.alpha(Tokens.color.accent, 0.18)
        border.width: 1
        border.color: Qt.alpha(Tokens.color.accent, 0.7)
    }

    // One place that takes every drag, so that what is under the pointer is
    // decided in one way. With the icons hidden the desktop takes none.
    DragDrop.DropArea {
        anchors.fill: parent
        enabled: DesktopPrefs.showIcons
        preventStealing: true
        onDragEnter: event => {
            if (DesktopFiles.draggedIds.length === 0 && desktop.filePaths(event).length === 0) {
                event.ignore();
                return;
            }
            desktop.dragOver(event);
        }
        onDragMove: event => desktop.dragOver(event)
        onDragLeave: desktop.dragLeft()
        onDrop: event => desktop.dropped(event)
    }

    Repeater {
        id: icons
        model: desktopModel

        delegate: DesktopIcon {
            view: desktop
        }
    }

    // Windows of their own, held by a plain object: a window owned by an item
    // would take that item's window as its parent.
    readonly property QtObject windows: QtObject {
        property WidgetMenu menu: WidgetMenu {}
        property DesktopTrashQuestion trashQuestion: DesktopTrashQuestion {}
    }
}
