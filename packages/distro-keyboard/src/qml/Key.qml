/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick

import org.@DISTRO_ID@.design

// One key. It acts as it goes down, like a key.
Rectangle {
    id: key

    property int code: 0
    property int modifier: -1

    readonly property int held: {
        keyboard.revision;
        return modifier < 0 ? 0 : keyboard.modifierState(modifier);
    }
    readonly property string label: {
        keyboard.revision;
        return keyboard.label(code);
    }
    readonly property string hint: {
        keyboard.revision;
        return keyboard.hint(code);
    }

    radius: Tokens.radius.tile
    color: held === 2 ? Tokens.color.accent : held === 1 ? Tokens.color.selectionTint
        : tap.pressed ? Tokens.color.controlPressed : hover.hovered ? Tokens.color.controlHover : Tokens.color.control

    Accessible.role: Accessible.Button
    Accessible.name: {
        keyboard.revision;
        return keyboard.name(code);
    }
    Accessible.checkable: modifier >= 0
    Accessible.checked: held > 0
    Accessible.onPressAction: {
        key.down();
        key.up();
    }

    function down() {
        if (modifier >= 0)
            keyboard.tapModifier(modifier);
        else if (code === 0)
            keyboard.Hide();
        else
            keyboard.press(code);
    }
    function up() {
        if (modifier < 0 && code !== 0)
            keyboard.release(code);
    }

    Text {
        anchors.centerIn: parent
        text: key.label
        textFormat: Text.PlainText
        color: key.held === 2 ? Tokens.color.textOnAccent : Tokens.color.text
        font.family: Tokens.font.family
        font.pixelSize: key.label.length > 1 ? Tokens.font.body : Tokens.font.title
    }
    Text {
        anchors.top: parent.top
        anchors.right: parent.right
        anchors.margins: Tokens.spacing.xs
        text: key.hint
        textFormat: Text.PlainText
        color: Tokens.color.textSecondary
        font.family: Tokens.font.family
        font.pixelSize: Tokens.font.small
    }

    HoverHandler {
        id: hover
    }
    TapHandler {
        id: tap
        gesturePolicy: TapHandler.ReleaseWithinBounds
        onPressedChanged: pressed ? key.down() : key.up()
    }
}
