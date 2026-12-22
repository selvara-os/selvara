/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Effects

// A panel inside a window that is born at its trigger (sections 5 and
// 7.3): it starts there, small and heavily blurred, and grows to its size
// while it sharpens; blur is the transition, not opacity. Closing is the
// exact reverse, and either can turn into the other midway, from where the
// panel is and at the speed it has. The trigger stays sharp.
//
// Put it in the item the trigger lives in (or any item over it), set
// trigger and open. With motion reduced it cross-fades in place.
Item {
    id: popover

    property Item trigger: null
    property bool open: false
    // The item whose picture shows through the glass.
    property Item backdrop: null
    // The side of the trigger the panel grows from.
    property int edge: Qt.TopEdge
    property real gap: Tokens.spacing.s
    property real padding: Tokens.spacing.m
    property real radius: Tokens.radius.menu
    default property alias content: holder.data

    // From 0, at the trigger, to 1, in place; a little past 1 while the
    // spring overshoots.
    property real progress: open ? 1 : 0
    Spring on progress {
        preset: Motion.snappy
        reduced: Spring.Fade
    }
    readonly property bool moving: progress > 0.001 && Math.abs(progress - 1) > 0.001

    implicitWidth: holder.childrenRect.width + padding * 2
    implicitHeight: holder.childrenRect.height + padding * 2
    width: implicitWidth
    height: implicitHeight
    visible: progress > 0.001

    // In place: centred on the trigger, on the chosen side of it.
    // Read again whenever the panel opens: the trigger may have moved.
    readonly property point triggerCentre: {
        popover.parent;
        popover.open;
        popover.visible;
        return trigger && parent ? trigger.mapToItem(parent, trigger.width / 2, trigger.height / 2) : Qt.point(0, 0);
    }
    x: Math.round(triggerCentre.x - width / 2)
    y: Math.round(edge === Qt.TopEdge ? triggerCentre.y - (trigger ? trigger.height / 2 : 0) - gap - height
                                      : triggerCentre.y + (trigger ? trigger.height / 2 : 0) + gap)

    // About the trigger's size at birth, never larger than the shared
    // starting scale.
    readonly property real bornScale: Math.min(Motion.bornScale, Math.max(0.3, trigger ? trigger.width / Math.max(1, width) : Motion.bornScale))
    readonly property real size: Motion.reduced ? 1 : bornScale + (1 - bornScale) * progress
    readonly property real haze: Motion.reduced ? 0 : Motion.bornBlur * Math.max(0, 1 - progress)

    Item {
        id: body
        anchors.fill: parent
        opacity: Motion.reduced ? Math.min(1, popover.progress) : Math.min(1, Math.max(0, popover.progress) / Motion.bornOpaqueAt)
        transform: Scale {
            origin.x: popover.width / 2
            origin.y: popover.edge === Qt.TopEdge ? popover.height + popover.gap + (popover.trigger ? popover.trigger.height / 2 : 0)
                                                  : -popover.gap - (popover.trigger ? popover.trigger.height / 2 : 0)
            xScale: popover.size
            yScale: popover.size
            onXScaleChanged: glass.place()
        }
        // The layer and its blur exist only while the panel moves: at rest
        // the text is drawn straight to the window, sharp.
        layer.enabled: popover.haze > 0.05
        layer.effect: MultiEffect {
            blurEnabled: true
            blurMax: 32
            blur: popover.haze / 32
            autoPaddingEnabled: true
        }

        Shadow {
            radius: popover.radius
        }
        Glass {
            id: glass
            anchors.fill: parent
            radius: popover.radius
            backdrop: popover.backdrop
            Item {
                id: holder
                x: popover.padding
                y: popover.padding
                width: popover.width - popover.padding * 2
                height: popover.height - popover.padding * 2
            }
        }
    }
}
