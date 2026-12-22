// SPDX-FileCopyrightText: 2026 Davide
// SPDX-License-Identifier: GPL-3.0-or-later
pragma Singleton
import QtQuick

// What the Store's icons ask of the catalog, for the picture of the icons
// alone: the app's own file in hicolor, found the way the catalog finds it.
QtObject {
    function originalIcon(name) {
        const known = {
            "vlc": "/usr/share/icons/hicolor/128x128/apps/vlc.png",
            "spectacle": "/usr/share/icons/hicolor/scalable/apps/spectacle.svg"
        };
        return known[name] ? "file://" + known[name] : "";
    }
    function hasIcon(name) {
        return name.length > 0 && originalIcon(name).toString().length > 0;
    }
}
