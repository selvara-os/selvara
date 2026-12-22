/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Templates as T

import org.kde.kirigami as Kirigami

// A search field (docs/beta1-spec.md 6.5): a pill with a quiet fill, a
// thin magnifier at the left and a round button that clears the text at
// the right. A search field is where the keyboard is from the moment its
// panel opens, so it shows no ring for that: the fill lifts a little and
// the caret says the rest. The ring appears only when the keyboard moved
// the focus onto it (Tab), as on every other control.
T.TextField {
    id: control

    // Larger text and symbol for the field of a full-screen surface.
    property bool large: false
    readonly property int symbolSize: large ? Tokens.size.icon : Tokens.size.iconSmall
    readonly property bool ringVisible: activeFocus && (focusReason === Qt.TabFocusReason || focusReason === Qt.BacktabFocusReason)

    implicitWidth: 240
    implicitHeight: large ? Tokens.size.launchpadSearchHeight : Tokens.size.fieldHeight

    leftPadding: Tokens.spacing.m + symbolSize + Tokens.spacing.s
    rightPadding: Tokens.spacing.m + (control.length > 0 ? clear.width + Tokens.spacing.xs : 0)
    topPadding: 0
    bottomPadding: 0

    color: Tokens.color.text
    selectionColor: Tokens.color.selectionTint
    selectedTextColor: Tokens.color.text
    placeholderTextColor: Tokens.color.textSecondary
    verticalAlignment: TextInput.AlignVCenter
    selectByMouse: true
    font.family: Tokens.font.family
    font.pixelSize: large ? Tokens.font.headline : Tokens.font.label
    font.weight: Tokens.font.medium

    Accessible.role: Accessible.EditableText
    Accessible.searchEdit: true

    Kirigami.Icon {
        x: Tokens.spacing.m
        anchors.verticalCenter: parent.verticalCenter
        width: control.symbolSize
        height: control.symbolSize
        source: "search-symbolic"
        isMask: true
        color: Tokens.color.textSecondary
    }

    // The text cursor sits at the left padding, where the placeholder
    // starts: the placeholder steps aside by the cursor and a hair more,
    // so the cursor is never drawn over its first letter.
    Text {
        x: control.leftPadding + Tokens.spacing.xxs + 1
        width: control.width - control.leftPadding - control.rightPadding - Tokens.spacing.xxs - 1
        height: control.height
        text: control.placeholderText
        textFormat: Text.PlainText
        font: control.font
        color: control.placeholderTextColor
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
        visible: !control.length && !control.preeditText
        renderType: control.renderType
    }

    // Clears the text: a small round button with a cross of two strokes.
    Rectangle {
        id: clear
        anchors.right: parent.right
        anchors.rightMargin: Tokens.spacing.s
        anchors.verticalCenter: parent.verticalCenter
        width: Tokens.size.icon
        height: width
        radius: width / 2
        // Pops in with the first letter and out with the last.
        property real shown: control.length > 0 ? 1 : 0
        Spring on shown {
            preset: Motion.micro
        }
        visible: shown > 0.01
        opacity: Math.min(1, shown)
        scale: Math.max(0, shown) * clearGive.value
        Give {
            id: clearGive
            pressed: clearTap.pressed
            hovered: clearHover.hovered
            press: Motion.iconPressGive
            lift: Motion.iconLift
        }
        color: clearHover.hovered ? Tokens.color.controlPressed : Tokens.color.controlHover
        // A pointer convenience; the keyboard selects all and deletes.
        Accessible.ignored: true

        Repeater {
            model: [45, -45]
            delegate: Rectangle {
                required property int modelData
                anchors.centerIn: parent
                width: Math.round(clear.width * 0.45)
                height: Tokens.size.symbolStroke
                radius: height / 2
                rotation: modelData
                antialiasing: true
                color: Tokens.color.text
            }
        }
        HoverHandler {
            id: clearHover
            cursorShape: Qt.ArrowCursor
        }
        TapHandler {
            id: clearTap
            enabled: control.length > 0
            onTapped: {
                control.clear();
                control.forceActiveFocus();
            }
        }
    }

    background: Rectangle {
        radius: height / 2
        color: control.activeFocus ? Tokens.color.controlHover : Tokens.color.control
        border.width: 1
        border.color: Tokens.color.separator

        Behavior on color {
            ColorAnimation { duration: Tokens.motion.fast }
        }

        Rectangle {
            anchors.fill: parent
            anchors.margins: -3
            radius: height / 2
            color: "transparent"
            border.width: 2
            border.color: Tokens.color.focusRing
            visible: control.ringVisible
        }
    }
}
