/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick

import ShellPrivate

// The right-click menu of a file or folder among Search's results: open it,
// or put a link to it on the desktop.
InlineMenu {
    id: menu

    property url file
    // The file was opened from the menu.
    signal launched()

    title: i18nc("@title:window accessible name", "File Menu")
    entries: {
        const url = menu.file;
        return [
            {
                text: i18nc("@action:inmenu", "Open"),
                iconName: "document-open-symbolic",
                run: () => {
                    SessionControl.openUrl(url);
                    menu.launched();
                },
            },
            { kind: "separator" },
            {
                text: i18nc("@action:inmenu puts a link to an application or file on the desktop", "Add to Desktop"),
                iconName: "user-desktop-symbolic",
                run: () => DesktopShortcuts.addFile(url),
            },
        ];
    }
}
