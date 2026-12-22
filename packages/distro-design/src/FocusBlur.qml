/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Effects

// Everything in it goes out of focus while active, with no darkening
// (section 6.6): what stays sharp is drawn outside it, above. Only for
// the full-screen launcher and important dialogs.
Item {
    id: focusBlur

    property bool active: false
    default property alias content: scene.data

    property real amount: active ? 1 : 0
    Spring on amount {
        preset: Motion.snappy
        reduced: Spring.Fade
    }

    Item {
        id: scene
        anchors.fill: parent
        layer.enabled: focusBlur.amount > 0.005 && !Motion.reduced
        layer.effect: MultiEffect {
            blurEnabled: true
            blurMax: Motion.focusBlur * 2
            blur: Math.min(1, Math.max(0, focusBlur.amount))
            autoPaddingEnabled: false
        }
    }
}
