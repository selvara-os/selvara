/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick

import ShellPrivate

// The fade in from black at the start of the session (ADR-0164): one
// curtain per screen, loaded by main.cpp before the rest of the shell so it
// is on screen before any other surface.
QtObject {
    id: root

    // Curtains that finished their fade; when all have, they are destroyed
    // so their windows give back the memory of their scene graphs.
    property int lifted: 0

    property Instantiator curtains: Instantiator {
        model: ScreenGuard.screens
        delegate: StartupCurtain {
            required property var modelData
            targetScreen: modelData
            onLiftedChanged: if (lifted) root.lifted++
        }
    }

    // Later, not inside the curtain's own animation or creation.
    onLiftedChanged: if (lifted >= curtains.count) Qt.callLater(() => curtains.active = false)
}
