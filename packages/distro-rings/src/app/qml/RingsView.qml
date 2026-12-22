// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick

import org.@DISTRO_ID@.design

// The rings as the rings of a tree trunk (ADR-0464): the oldest inside,
// the newest outside, each a little uneven like wood. Rings made before an
// update are in the brand green, the user's own in the accent colour, the
// others quiet. The selection is a ring of light that glides from ring to
// ring on a spring; the trunk grows from its pith when the window opens.
// Arrow keys move the selection (outward is newer), Home and End jump to
// the oldest and the newest.
Item {
    id: view

    // The rings, oldest first (RingsCore.rings).
    property var ringList: []
    property int currentIndex: ringList.length - 1
    property int hoverIndex: -1
    // The focus ring shows once the keyboard is used, as for buttons.
    property bool keyboardUsed: false
    // A ring's short description for screen readers and the label.
    property var describe: function (ring) { return ""; }

    signal activated(int index)

    activeFocusOnTab: true
    Accessible.role: Accessible.List
    Accessible.name: i18nc("@label accessible", "Rings, the newest outside")
    Accessible.description: currentIndex >= 0 && currentIndex < ringList.length ? describe(ringList[currentIndex]) : ""

    readonly property real outer: Math.max(0, Math.min(width, height) / 2 - Tokens.spacing.xl)
    readonly property real pith: outer * 0.12
    readonly property real step: ringList.length > 0 ? (outer - pith) / ringList.length : 0

    function radiusOf(index) {
        return pith + (index + 1) * step;
    }

    // A stable unevenness for each ring, from its name.
    function seed(name) {
        let h = 0;
        for (let i = 0; i < name.length; ++i)
            h = (h * 31 + name.charCodeAt(i)) % 100003;
        return h;
    }
    // Worked out once for each list: read for every point of every ring.
    readonly property var seeds: ringList.map(ring => seed(ring.name))
    function wobble(index, angle) {
        if (index < 0 || index >= seeds.length)
            return 1;
        const s = seeds[index];
        return 1 + 0.007 * Math.sin(3 * angle + s % 7) + 0.005 * Math.sin(5 * angle + s % 11) + 0.003 * Math.sin(9 * angle + s % 13);
    }

    // The accent can be the brand green: the user's own rings are told
    // apart by a stronger, neutral ink instead.
    function inkOf(ring) {
        if (ring.kind === "update")
            return Tokens.color.brand;
        if (ring.kind === "manual")
            return Tokens.color.textSecondary;
        return Tokens.color.textTertiary;
    }

    // The ring under a point, or -1.
    function indexAt(x, y) {
        const dx = x - width / 2, dy = y - height / 2;
        const distance = Math.sqrt(dx * dx + dy * dy);
        if (ringList.length === 0 || distance > outer + step / 2 || distance < pith - step / 2)
            return -1;
        const angle = Math.atan2(dy, dx);
        let best = -1, bestGap = step;
        for (let i = 0; i < ringList.length; ++i) {
            const gap = Math.abs(distance - radiusOf(i) * wobble(i, angle));
            if (gap < bestGap) {
                bestGap = gap;
                best = i;
            }
        }
        return best;
    }

    function select(index) {
        if (ringList.length === 0)
            return;
        // The owner moves currentIndex (it is bound there).
        activated(Math.max(0, Math.min(ringList.length - 1, index)));
    }

    // The trunk grows from the pith once.
    property real growth: 0
    Spring on growth {
        preset: Motion.glide
    }
    Component.onCompleted: growth = 1

    // The ring of light follows the selection.
    property real lightRadius: currentIndex >= 0 ? radiusOf(currentIndex) : 0
    Spring on lightRadius {
        preset: Motion.snappy
    }

    // Focus that comes back after the window's first one came from the
    // keyboard (Tab) unless a click follows.
    property int focusCount: 0
    onActiveFocusChanged: {
        if (activeFocus && ++focusCount > 1)
            keyboardUsed = true;
    }

    // The trunk is painted only when it changes. The light of the selection
    // and of the pointer is a sheet of its own, so a glide or a hover does
    // not draw every ring again (with many rings the window lagged). The
    // growth is a scale of both sheets and paints nothing.
    function repaintAll() {
        trunk.requestPaint();
        light.requestPaint();
    }
    onLightRadiusChanged: light.requestPaint()
    onHoverIndexChanged: light.requestPaint()
    onCurrentIndexChanged: light.requestPaint()
    onSeedsChanged: repaintAll()
    onWidthChanged: repaintAll()
    onHeightChanged: repaintAll()

    Connections {
        target: Tokens
        function onDarkChanged() {
            view.repaintAll();
        }
    }

    function ringPath(ctx, index, radius) {
        const cx = width / 2, cy = height / 2, steps = 120;
        ctx.beginPath();
        for (let i = 0; i <= steps; ++i) {
            const a = 2 * Math.PI * i / steps;
            const r = radius * wobble(index, a);
            const x = cx + r * Math.cos(a), y = cy + r * Math.sin(a);
            if (i === 0)
                ctx.moveTo(x, y);
            else
                ctx.lineTo(x, y);
        }
        ctx.closePath();
    }

    Keys.onPressed: event => {
        keyboardUsed = true;
        if (event.key === Qt.Key_Up || event.key === Qt.Key_Right) {
            select(currentIndex + 1);
            event.accepted = true;
        } else if (event.key === Qt.Key_Down || event.key === Qt.Key_Left) {
            select(currentIndex - 1);
            event.accepted = true;
        } else if (event.key === Qt.Key_Home) {
            select(0);
            event.accepted = true;
        } else if (event.key === Qt.Key_End) {
            select(ringList.length - 1);
            event.accepted = true;
        }
    }

    Canvas {
        id: trunk
        anchors.fill: parent
        scale: view.growth

        onPaint: {
            const ctx = getContext("2d");
            ctx.reset();
            if (view.outer <= 0)
                return;
            const cx = width / 2, cy = height / 2;
            // The trunk: a quiet disc with a rim like bark.
            if (view.ringList.length > 0) {
                view.ringPath(ctx, view.ringList.length - 1, view.outer + Tokens.spacing.m);
                ctx.fillStyle = Tokens.color.surface1;
                ctx.fill();
                ctx.lineWidth = 1;
                ctx.strokeStyle = Tokens.color.border;
                ctx.stroke();
            }
            // The pith.
            ctx.beginPath();
            ctx.arc(cx, cy, Math.max(2, view.pith * 0.45), 0, 2 * Math.PI);
            ctx.fillStyle = Tokens.color.textTertiary;
            ctx.fill();

            ctx.lineWidth = 2;
            for (let i = 0; i < view.ringList.length; ++i) {
                const ring = view.ringList[i];
                view.ringPath(ctx, i, view.radiusOf(i));
                ctx.strokeStyle = view.inkOf(ring);
                ctx.globalAlpha = ring.kind === "update" || ring.kind === "manual" ? 0.85 : 0.6;
                ctx.stroke();
            }
            ctx.globalAlpha = 1;
        }
    }

    Canvas {
        id: light
        anchors.fill: parent
        scale: view.growth

        onPaint: {
            const ctx = getContext("2d");
            ctx.reset();
            if (view.outer <= 0)
                return;
            if (view.hoverIndex >= 0 && view.hoverIndex < view.ringList.length) {
                view.ringPath(ctx, view.hoverIndex, view.radiusOf(view.hoverIndex));
                ctx.lineWidth = 3;
                ctx.strokeStyle = view.inkOf(view.ringList[view.hoverIndex]);
                ctx.stroke();
            }
            if (view.currentIndex >= 0 && view.currentIndex < view.ringList.length) {
                view.ringPath(ctx, view.currentIndex, view.lightRadius);
                ctx.lineWidth = Math.max(4, Math.min(10, view.step * 0.45));
                ctx.strokeStyle = Tokens.color.selectionTint;
                ctx.stroke();
                ctx.lineWidth = 3;
                ctx.strokeStyle = Tokens.color.accent;
                ctx.stroke();
            }
        }
    }

    // The focus ring of the whole trunk.
    Rectangle {
        anchors.centerIn: parent
        width: 2 * view.outer + 2 * Tokens.spacing.l
        height: width
        radius: width / 2
        color: "transparent"
        border.width: 2
        border.color: Tokens.color.focusRing
        visible: view.activeFocus && view.keyboardUsed
    }

    MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        Accessible.name: i18nc("@label accessible", "Rings, the newest outside")
        cursorShape: view.hoverIndex >= 0 ? Qt.PointingHandCursor : Qt.ArrowCursor
        onPositionChanged: mouse => view.hoverIndex = view.indexAt(mouse.x, mouse.y)
        onExited: view.hoverIndex = -1
        onClicked: mouse => {
            view.forceActiveFocus();
            view.keyboardUsed = false;
            const index = view.indexAt(mouse.x, mouse.y);
            if (index >= 0)
                view.select(index);
        }
    }

    // Each ring for screen readers.
    Repeater {
        model: view.ringList.length
        Item {
            required property int index
            Accessible.role: Accessible.ListItem
            Accessible.name: view.describe(view.ringList[index])
            Accessible.selected: index === view.currentIndex
            Accessible.selectable: true
            Accessible.onPressAction: view.select(index)
        }
    }
}
