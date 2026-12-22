// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Layouts

import org.@DISTRO_ID@.design

// One state of the question (asking, working, done, failed): it lives in its
// host the whole time and crosses over with the next one on the shared
// spring, growing a little as it arrives. Hidden pages are out of the focus
// order and of the screen reader's view.
ColumnLayout {
    id: page

    property bool active: false
    // Vertically centred in the host, or at its top.
    property bool centered: true

    property real presence: active ? 1 : 0
    Spring on presence {
        preset: Motion.snappy
        reduced: Spring.Fade
    }

    anchors.left: parent.left
    anchors.right: parent.right
    y: centered ? Math.max(0, Math.round((parent.height - height) / 2)) : 0
    spacing: Tokens.spacing.m
    // The page that leaves is gone before the one that arrives is there, so
    // that their words never sit on top of each other. Hidden pages keep their
    // place in the layout (they are only transparent), so that the window,
    // which is as tall as the tallest of them, never changes size.
    readonly property real shown: Math.max(0, Math.min(1, presence))
    opacity: active ? Math.max(0, Math.min(1, (presence - 0.25) / 0.75)) : shown * shown * shown
    scale: 0.97 + 0.03 * shown
    transformOrigin: Item.Center
    enabled: active
    Accessible.ignored: !active
}
