/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick

import org.@DISTRO_ID@.design

import ShellPrivate

// The right-click menu of the empty desktop: View, New, Paste, a terminal,
// widgets, the wallpaper and the displays. A panel of the shell like every
// other menu, born at the pointer, with its flyouts beside it
// (DesktopMenuPanel). A widget keeps its own menu (WidgetMenu).
ShellPopup {
    id: desktopMenu

    // "Add Widget…" was chosen; x and y are where the menu was opened.
    signal addWidgetRequested(real x, real y)

    // The pointer's place on the screen.
    property point pointer: Qt.point(0, 0)
    // Both read when the menu opens.
    property bool clipboardFiles: false
    property bool macKeys: false

    function openAtPoint(screen, x, y) {
        if (opened)
            close();
        targetScreen = screen;
        stopPointer();
        rootPanel.openChild = null;
        clipboardFiles = DesktopActions.clipboardHasFiles();
        macKeys = Appearance.shortcutScheme === "macos";
        pointer = Qt.point(x, y);
        triggerX = x;
        triggerY = y;
        triggerWidth = 0;
        open();
    }
    // A row that closes the menu was chosen.
    function choose(entry) {
        close();
        entry.run();
    }

    readonly property var flyouts: [viewPanel, sortPanel, sizePanel, alignPanel, showPanel, newPanel]
    function stopPointer() {
        rootPanel.stopPointer();
        for (const flyout of flyouts)
            flyout.stopPointer();
    }

    function sortRow(key, text, iconName) {
        return { text: text, iconName: iconName, checked: () => DesktopPrefs.sortBy === key,
            run: () => DesktopPrefs.arrange(key) };
    }
    function sizeRow(size, text, iconName) {
        return { text: text, iconName: iconName, checked: () => DesktopPrefs.iconSize === size,
            run: () => DesktopPrefs.iconSize = size };
    }

    function alignRow(side, text, iconName) {
        return { text: text, iconName: iconName, checked: () => DesktopPrefs.alignment === side,
            run: () => DesktopPrefs.alignment = side };
    }

    title: i18nc("@title:window accessible name", "Desktop Menu")
    panelRadius: Tokens.radius.menu
    panelWidth: rootPanel.naturalWidth
    panelHeight: rootPanel.naturalHeight
    // At the pointer, kept inside the screen.
    panelX: Math.max(Tokens.size.panelGap, Math.min(pointer.x, screenWidth - panelWidth - Tokens.size.panelGap))
    panelY: Math.max(Tokens.size.panelGap, Math.min(pointer.y, screenHeight - panelHeight - Tokens.size.panelGap))
    // Every flyout, so the surface keeps one size while they come and go.
    reservedArea: {
        let left = viewPanel.geometry.x;
        let top = viewPanel.geometry.y;
        let right = left + viewPanel.geometry.width;
        let bottom = top + viewPanel.geometry.height;
        for (const flyout of flyouts) {
            const area = flyout.geometry;
            left = Math.min(left, area.x);
            top = Math.min(top, area.y);
            right = Math.max(right, area.x + area.width);
            bottom = Math.max(bottom, area.y + area.height);
        }
        return Qt.rect(left, top, right - left, bottom - top);
    }

    onOpenedChanged: {
        if (opened)
            Qt.callLater(() => rootPanel.focusFirst());
        else
            stopPointer();
    }

    DesktopMenuPanel {
        id: rootPanel

        menu: desktopMenu
        entries: [
            { text: i18nc("@action:inmenu submenu: how the desktop looks", "View"),
              iconName: "view-grid-symbolic", submenu: viewPanel },
            { separator: true },
            { text: i18nc("@action:inmenu submenu: make something new on the desktop", "New"),
              iconName: "list-add-symbolic", submenu: newPanel },
            { text: i18nc("@action:inmenu paste the copied files on the desktop", "Paste"),
              iconName: "edit-paste-symbolic",
              hint: () => desktopMenu.macKeys ? i18nc("@info keyboard shortcut of Paste with the macOS shortcut scheme", "Command+V")
                                       : i18nc("@info keyboard shortcut of Paste", "Ctrl+V"),
              enabled: () => desktopMenu.clipboardFiles,
              run: () => DesktopActions.paste() },
            { text: i18nc("@action:inmenu a terminal in the Desktop folder", "Open Terminal Here"),
              iconName: "utilities-terminal-symbolic",
              run: () => DesktopActions.openTerminalHere() },
            { separator: true },
            { text: i18nc("@action:inmenu opens the list of widgets", "Add Widget…"),
              iconName: "view-app-grid-symbolic",
              run: () => desktopMenu.addWidgetRequested(desktopMenu.pointer.x, desktopMenu.pointer.y) },
            { separator: true },
            { text: i18nc("@action:inmenu opens Settings", "Change Wallpaper…"),
              iconName: "preferences-desktop-wallpaper-symbolic",
              run: () => SessionControl.openSettings("kcm_@DISTRO_ID@_wallpaper") },
            { text: i18nc("@action:inmenu opens Settings", "Display Settings…"),
              iconName: "preferences-desktop-display-symbolic",
              run: () => SessionControl.openSettings("kcm_@DISTRO_ID@_displays") }
        ]
    }

    beside: [
        DesktopMenuPanel {
            id: viewPanel

            menu: desktopMenu
            parentPanel: rootPanel
            entries: [
                { text: i18nc("@action:inmenu submenu: the order of the desktop's icons", "Sort by"),
                  iconName: "view-sort-ascending-symbolic", submenu: sortPanel },
                { text: i18nc("@action:inmenu submenu: how large the desktop's icons are", "Icon size"),
                  iconName: "zoom-fit-best-symbolic", submenu: sizePanel },
                { text: i18nc("@action:inmenu submenu: the side of the screen the desktop's icons start from", "Align"),
                  iconName: "format-justify-right-symbolic", submenu: alignPanel },
                { text: i18nc("@option:check in the desktop's menu", "Show desktop icons"),
                  iconName: "view-reveal-symbolic",
                  checked: () => DesktopPrefs.showIcons,
                  run: () => DesktopPrefs.showIcons = !DesktopPrefs.showIcons },
                { text: i18nc("@action:inmenu submenu: the places shown among the desktop's icons", "Show on desktop"),
                  iconName: "user-desktop-symbolic", submenu: showPanel }
            ]
        },
        DesktopMenuPanel {
            id: sortPanel

            menu: desktopMenu
            parentPanel: viewPanel
            entries: [
                desktopMenu.sortRow("name", i18nc("@option:radio sort the desktop's icons by", "Name"), "insert-text-symbolic"),
                desktopMenu.sortRow("modified", i18nc("@option:radio sort the desktop's icons by", "Date modified"), "document-open-recent-symbolic"),
                desktopMenu.sortRow("type", i18nc("@option:radio sort the desktop's icons by", "Type"), "tag-symbolic"),
                desktopMenu.sortRow("size", i18nc("@option:radio sort the desktop's icons by", "Size"), "drive-harddisk-symbolic")
            ]
        },
        DesktopMenuPanel {
            id: sizePanel

            menu: desktopMenu
            parentPanel: viewPanel
            entries: [
                desktopMenu.sizeRow("small", i18nc("@option:radio size of the desktop's icons", "Small"), "zoom-out-symbolic"),
                desktopMenu.sizeRow("medium", i18nc("@option:radio size of the desktop's icons", "Medium"), "zoom-original-symbolic"),
                desktopMenu.sizeRow("large", i18nc("@option:radio size of the desktop's icons", "Large"), "zoom-in-symbolic")
            ]
        },
        DesktopMenuPanel {
            id: alignPanel

            menu: desktopMenu
            parentPanel: viewPanel
            entries: [
                desktopMenu.alignRow("left", i18nc("@option:radio align the desktop's icons", "Left"), "format-justify-left-symbolic"),
                desktopMenu.alignRow("right", i18nc("@option:radio align the desktop's icons", "Right"), "format-justify-right-symbolic")
            ]
        },
        DesktopMenuPanel {
            id: showPanel

            menu: desktopMenu
            parentPanel: viewPanel
            // Several can be switched in one go: the menu stays open.
            entries: [
                { text: i18nc("@option:check shown on the desktop", "Trash"), iconName: "user-trash-symbolic",
                  checked: () => DesktopPrefs.showTrash, keepOpen: true,
                  run: () => DesktopPrefs.showTrash = !DesktopPrefs.showTrash },
                { text: i18nc("@option:check shown on the desktop", "Home folder"), iconName: "user-home-symbolic",
                  checked: () => DesktopPrefs.showHome, keepOpen: true,
                  run: () => DesktopPrefs.showHome = !DesktopPrefs.showHome },
                { text: i18nc("@option:check shown on the desktop: disks and USB drives", "Drives"),
                  iconName: "drive-removable-media-symbolic",
                  checked: () => DesktopPrefs.showDrives, keepOpen: true,
                  run: () => DesktopPrefs.showDrives = !DesktopPrefs.showDrives }
            ]
        },
        DesktopMenuPanel {
            id: newPanel

            menu: desktopMenu
            parentPanel: rootPanel
            entries: [
                { text: i18nc("@action:inmenu make a new folder", "Folder"), iconName: "folder-new-symbolic",
                  run: () => DesktopActions.newFolder() },
                { text: i18nc("@action:inmenu make a new text file", "Text File"), iconName: "document-new-symbolic",
                  run: () => DesktopActions.newTextFile() }
            ]
        }
    ]
}
