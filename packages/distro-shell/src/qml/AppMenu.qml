/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick

import ShellPrivate

// The right-click menu of an application in the launcher, in Search and in
// the App menu: open it, as usual or, on a computer with two graphics cards
// (docs/beta1-spec.md 19, ADR-0313), on the dedicated card, put it on the
// taskbar or take it off, and add it to the desktop.
InlineMenu {
    id: menu

    property string desktopId: ""
    // The application was started from the menu.
    signal launched()

    // The taskbar keeps its applications in this setting and follows it.
    readonly property string launcherUrl: "applications:" + desktopId.replace(/\.desktop$/, "") + ".desktop"
    // The browser may stand there by its role, not by its name.
    function isThis(url) {
        return url === launcherUrl || (url === "preferred://browser" && AppsModel.appMenuApps([url], 1)[0] === launcherUrl.slice(13));
    }
    function setPinned(pin) {
        const others = Settings.launchers.filter(url => !isThis(url));
        Settings.launchers = pin ? others.concat([launcherUrl]) : others;
    }

    title: i18nc("@title:window accessible name", "Application Menu")
    entries: {
        const id = menu.desktopId;
        const dedicated = AppsModel.hasDedicatedGpu();
        const pinned = Settings.launchers.some(url => menu.isThis(url));
        const addable = DesktopShortcuts.canAddApplication(id);
        return [
            {
                text: i18nc("@action:inmenu", "Open"),
                iconName: "document-open-symbolic",
                run: () => {
                    AppsModel.launch(id);
                    menu.launched();
                },
            },
            {
                text: i18nc("@action:inmenu", "Open with Dedicated Graphics"),
                iconName: "video-display-symbolic",
                visible: dedicated,
                run: () => {
                    AppsModel.launchOnDedicatedGpu(id);
                    menu.launched();
                },
            },
            { kind: "separator", visible: addable || pinned },
            {
                text: pinned ? i18nc("@action:inmenu", "Unpin from taskbar") : i18nc("@action:inmenu", "Pin to taskbar"),
                iconName: pinned ? "window-unpin-symbolic" : "window-pin-symbolic",
                visible: addable || pinned,
                run: () => menu.setPinned(!pinned),
            },
            {
                text: i18nc("@action:inmenu puts a link to an application or file on the desktop", "Add to Desktop"),
                iconName: "user-desktop-symbolic",
                visible: addable,
                run: () => DesktopShortcuts.addApplication(id),
            },
        ];
    }
}
