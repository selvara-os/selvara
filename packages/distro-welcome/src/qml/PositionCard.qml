/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import org.@DISTRO_ID@.design

// One edge for the taskbar, as a small picture of a screen with the bar on
// it, floating or snapped and with its icons where the settings put them,
// and the edge's name under it.
Item {
    id: card

    // "bottom", "top", "left" or "right".
    required property string edge
    required property string name
    property bool snapped: false
    property bool centered: false
    property bool selected: false
    signal picked()

    readonly property bool upright: edge === "left" || edge === "right"

    implicitWidth: 150
    implicitHeight: screen.height + label.implicitHeight + Tokens.spacing.s

    activeFocusOnTab: true
    Accessible.role: Accessible.RadioButton
    Accessible.name: name
    Accessible.checked: selected
    Accessible.onPressAction: picked()
    Keys.onReturnPressed: picked()
    Keys.onEnterPressed: picked()
    Keys.onSpacePressed: picked()

    HoverHandler {
        id: hover
    }
    TapHandler {
        onTapped: card.picked()
    }

    Rectangle {
        id: screen
        width: parent.width
        height: Math.round(width * 10 / 16)
        radius: Tokens.radius.m
        color: Tokens.mix(Tokens.color.surface2, Tokens.color.brand, 0.28)
        border.width: card.selected || card.activeFocus ? 2 : 1
        border.color: card.activeFocus ? Tokens.color.focusRing : card.selected ? Tokens.color.accent
            : hover.hovered ? Tokens.color.controlPressed : Tokens.color.separator

        Rectangle {
            id: bar
            readonly property int gap: card.snapped ? 2 : 5
            readonly property int inset: card.snapped ? 2 : 10
            readonly property int thickness: 12
            width: card.upright ? thickness : parent.width - inset * 2
            height: card.upright ? parent.height - inset * 2 : thickness
            x: card.edge === "left" ? gap : card.edge === "right" ? parent.width - width - gap : inset
            y: card.edge === "top" ? gap : card.edge === "bottom" ? parent.height - height - gap : inset
            radius: card.snapped ? 1 : 5
            color: Qt.alpha(Tokens.color.text, 0.28)

            Grid {
                readonly property real length: card.upright ? height : width
                columns: card.upright ? 1 : 4
                spacing: 3
                x: card.upright ? 3 : card.centered ? Math.round((bar.width - width) / 2) : 3
                y: !card.upright ? 3 : card.centered ? Math.round((bar.height - height) / 2) : 3
                Repeater {
                    model: 4
                    delegate: Rectangle {
                        required property int index
                        width: 6
                        height: 6
                        radius: 2
                        color: index === 0 ? Tokens.color.accent : Tokens.color.text
                    }
                }
            }
        }
    }

    Text {
        id: label
        anchors.top: screen.bottom
        anchors.topMargin: Tokens.spacing.s
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        elide: Text.ElideRight
        text: card.name
        textFormat: Text.PlainText
        color: Tokens.color.text
        font.family: Tokens.font.family
        font.pixelSize: Tokens.font.caption
        font.weight: card.selected ? Tokens.font.semibold : Tokens.font.medium
    }
}
