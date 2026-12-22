/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick

import org.@DISTRO_ID@.design

// A figure whose characters roll as they change: the old one leaves
// upwards while the new one comes from below (a plain cross-fade with
// motion reduced). Tabular figures in the data face; the room kept is that
// of the widest text it will show, so nothing around it moves. A screen
// reader hears the text of the activity, not these cells.
Item {
    id: roll

    property string text
    // The widest text this figure gets; empty keeps the room of the text.
    property string widest
    property color color: Tokens.color.text
    property real pixelSize: Tokens.font.label
    property int weight: Tokens.font.medium
    // Off where nothing may move (the figure is not on screen).
    property bool animate: true
    // To the right of its room (the pill) or to the left (the popover).
    property bool alignRight: true

    implicitWidth: Math.max(Math.ceil(measure.advanceWidth), cells.implicitWidth)
    implicitHeight: Math.ceil(metrics.height)

    Accessible.role: Accessible.StaticText
    Accessible.name: text

    TextMetrics {
        id: measure
        text: roll.widest.length > 0 ? roll.widest : roll.text
        font.family: Tokens.font.data
        font.pixelSize: roll.pixelSize
        font.weight: roll.weight
        font.features: Tokens.font.tabular
    }
    FontMetrics {
        id: metrics
        font: measure.font
    }

    Row {
        id: cells
        anchors.right: roll.alignRight ? parent.right : undefined
        anchors.left: roll.alignRight ? undefined : parent.left

        Repeater {
            model: roll.text.length
            delegate: Item {
                id: cell
                required property int index
                readonly property string wanted: roll.text.charAt(index)
                property string current: wanted
                property string previous: ""
                // 0 the old character, 1 the new one.
                property real turned: 1
                property bool ready: false

                width: now.implicitWidth
                height: roll.implicitHeight
                clip: turned < 1

                onWantedChanged: {
                    if (!ready || wanted === current)
                        return;
                    previous = current;
                    current = wanted;
                    if (roll.animate && roll.visible && Tokens.motion.enabled) {
                        turn.restart();
                    } else {
                        turned = 1;
                    }
                }
                Component.onCompleted: {
                    current = wanted;
                    ready = true;
                }

                NumberAnimation {
                    id: turn
                    target: cell
                    property: "turned"
                    from: 0
                    to: 1
                    duration: Tokens.motion.normal
                    easing.type: Tokens.motion.easing
                }

                Text {
                    id: before
                    visible: cell.turned < 1
                    y: Motion.reduced ? 0 : -Math.round(cell.height * 0.8 * cell.turned)
                    opacity: 1 - cell.turned
                    text: cell.previous
                    textFormat: Text.PlainText
                    color: roll.color
                    font: measure.font
                    Accessible.ignored: true
                }
                Text {
                    id: now
                    y: Motion.reduced ? 0 : Math.round(cell.height * 0.8 * (1 - cell.turned))
                    opacity: cell.turned
                    text: cell.current
                    textFormat: Text.PlainText
                    color: roll.color
                    font: measure.font
                    Accessible.ignored: true
                }
            }
        }
    }
}
