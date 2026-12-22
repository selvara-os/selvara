// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import org.@DISTRO_ID@.design

// The panel's shadow, surface and glass, as LookPanel.qml draws them around the
// content (and once into the picture the software surround is cut from).
Item {
    readonly property bool plain: glass.plain
    // Nothing blurs what is behind: the surface is opaque.
    property bool solid: false
    // 0 while the compositor blurs what is behind the panel, 1 while it
    // does not (the panel moving): the surface is then opaque, and settles
    // into the glass when the blur comes back.
    property real solidify: 0

    Shadow {
        level: Tokens.shadow.panel
    }
    // The card's own surface: opaque when there is no blur to show, so the
    // panel is never a transparent or white hole on the screen.
    Rectangle {
        anchors.fill: parent
        radius: Tokens.radius.panel
        color: Qt.alpha(Tokens.color.panel, Tokens.glass.blur && !solid ? 0.55 + 0.45 * solidify : 1)
        border.width: 1
        border.color: Tokens.color.separator
    }
    Glass {
        id: glass
        anchors.fill: parent
        radius: Tokens.radius.panel
    }
}
