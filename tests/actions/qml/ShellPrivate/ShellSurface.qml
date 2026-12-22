// SPDX-FileCopyrightText: 2026 Davide
// SPDX-License-Identifier: GPL-3.0-or-later
pragma Singleton
import QtQuick

// The layer-shell placement needs a compositor: nothing to do offscreen.
QtObject {
    function setLayerPosition(window, x, y) {
    }
    function releaseWhenHidden(window) {
    }
}
