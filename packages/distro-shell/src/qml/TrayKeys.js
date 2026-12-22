// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

// What names a background application's icon in the list of those kept on
// the taskbar: its own id; for the ids many programs of one toolkit share,
// its title as well.
.pragma library

function keyOf(itemId, title) {
    const id = String(itemId || "");
    return id.length === 0 || /^chrome_status_icon_\d+$/.test(id) ? id + "/" + String(title || "") : id;
}
