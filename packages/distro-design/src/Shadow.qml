/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Effects

// The shadow of a panel, a menu or a popover (section 6.5): a contact
// shadow and a short soft one, small and crisp. It fills its parent and
// draws around it; put it under the surface.
Item {
    id: shadow

    property real radius: Tokens.radius.panel
    property QtObject level: Tokens.shadow.panel

    anchors.fill: parent

    Rectangle {
        id: caster
        anchors.fill: parent
        radius: shadow.radius
        color: "black"
        visible: false
        layer.enabled: true
    }
    MultiEffect {
        anchors.fill: parent
        source: caster
        shadowEnabled: true
        shadowColor: "black"
        shadowOpacity: shadow.level.opacity
        shadowVerticalOffset: shadow.level.offset
        shadowBlur: shadow.level.blur / 32
        blurMax: 32
        // Only the shadow: the caster itself is not drawn.
        colorization: 0
        opacity: 1
        maskEnabled: true
        maskInverted: true
        maskSource: caster
        autoPaddingEnabled: true
    }
    MultiEffect {
        anchors.fill: parent
        source: caster
        shadowEnabled: true
        shadowColor: "black"
        shadowOpacity: shadow.level.contactOpacity
        shadowVerticalOffset: shadow.level.contactOffset
        shadowBlur: shadow.level.contactBlur / 32
        blurMax: 32
        maskEnabled: true
        maskInverted: true
        maskSource: caster
        autoPaddingEnabled: true
    }
}
