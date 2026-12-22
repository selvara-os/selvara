/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import org.kde.plasma.workspace.keyboardlayout as Keyboard

// KWin's keyboard layouts (org.kde.keyboard on the session bus), for the
// login screen on Wayland, where SDDM's own keyboard model has no layouts.
// Loaded apart (a Loader), so a missing module only hides the layout
// button (ADR-0521).
Item {
    readonly property var layouts: kwin.layoutsList
    readonly property int current: kwin.layout
    function choose(index) {
        kwin.layout = index;
    }

    Keyboard.KeyboardLayout {
        id: kwin
    }
}
