/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick

// The fill of the chosen row or segment, one for the whole list, that
// slides to the choice. It takes the place of target, which must share its
// parent's coordinates. It slides only while glide is true: set it false
// when the list is rebuilt (a search), so the fill is simply there.
Rectangle {
    id: highlight

    property Item target: null
    property real targetOffset: 0
    property bool glide: true

    visible: target !== null
    x: target ? target.x + targetOffset : 0
    y: target ? target.y : 0
    width: target ? target.width : 0
    height: target ? target.height : 0

    property bool settled: false
    property Timer settleTimer: Timer {
        interval: Motion.settle
        running: true
        onTriggered: highlight.settled = true
    }
    readonly property bool sliding: settled && glide && Tokens.motion.enabled && !Motion.reduced

    Spring on x {
        enabled: highlight.sliding
        preset: Motion.snappy
    }
    Spring on y {
        enabled: highlight.sliding
        preset: Motion.snappy
    }
    Spring on width {
        enabled: highlight.sliding
        preset: Motion.morph
    }
}
