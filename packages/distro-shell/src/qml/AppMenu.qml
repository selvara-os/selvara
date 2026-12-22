/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick

import ShellPrivate

// The right-click menu of an application in the launcher, in Search and in
// the App menu: open it, as usual or, on a computer with two graphics cards
// (docs/beta1-spec.md 19, ADR-0313), on the dedicated card, and add it to
// the desktop.
InlineMenu {
    id: menu

    property string desktopId: ""
    // The application was started from the menu.
    signal launched()

    title: i18nc("@title:window accessible name", "Application Menu")
    entries: {
        const id = menu.desktopId;
        const dedicated = AppsModel.hasDedicatedGpu();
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
            { kind: "separator", visible: addable },
            {
                text: i18nc("@action:inmenu puts a link to an application or file on the desktop", "Add to Desktop"),
                iconName: "user-desktop-symbolic",
                visible: addable,
                run: () => DesktopShortcuts.addApplication(id),
            },
        ];
    }
}
