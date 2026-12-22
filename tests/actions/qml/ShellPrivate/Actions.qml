// SPDX-FileCopyrightText: 2026 Davide
// SPDX-License-Identifier: GPL-3.0-or-later
pragma Singleton
import QtQuick

// What the shell's registry gives the menu, as a list the test fills
// (the registry itself is tested in autotests/actionregistrytest.cpp).
ListModel {
    property string menuShortcut: "Meta+A"
    property var triggered: []
    signal menuRequested()
    signal targetNeeded()
    function trigger(id) {
        triggered = triggered.concat([id]);
    }
}
