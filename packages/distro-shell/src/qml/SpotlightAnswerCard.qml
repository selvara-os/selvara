/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick

import org.kde.kirigami as Kirigami

import org.@DISTRO_ID@.design

// The instant answer at the top of Search's results: the result large, how
// the text was read under it, and other forms of it as chips. One item that
// stays while its words change, so typing never makes it blink.
Item {
    id: card

    // SpotlightEngine.answers.
    required property var answers
    property bool shown: false
    // Return acts on this card; selected is -1 for the result, else a chip.
    property bool current: false
    property int selected: -1
    // What was just copied: -1 the result, a chip's number, -2 nothing.
    property int copied: -2

    signal used()

    // The room the card takes above the other results.
    readonly property real targetRoom: body.height
    property real room: shown ? body.height : 0
    Spring on room {
        preset: Motion.snappy
        epsilon: 0.5
    }
    property real presence: shown ? 1 : 0
    Spring on presence {
        preset: Motion.snappy
    }

    function copy(index) {
        if (!card.answers.copy(index))
            return;
        card.copied = index;
        feedback.restart();
        card.used();
    }

    Connections {
        target: card.answers
        function onAnswerChanged() {
            card.copied = -2;
        }
    }
    Timer {
        id: feedback
        interval: 1600
        onTriggered: card.copied = -2
    }

    implicitHeight: Math.max(0, room)
    height: implicitHeight
    visible: shown || presence > 0.01
    clip: true

    Rectangle {
        id: body

        width: parent.width
        height: content.implicitHeight + Tokens.spacing.m * 2
        radius: Tokens.radius.row
        color: card.current && card.selected < 0 ? Tokens.color.selectionTint : hover.hovered ? Tokens.color.controlHover : "transparent"
        border.width: 1
        border.color: card.current ? Tokens.color.accent : Tokens.color.separator
        opacity: Math.min(1, card.presence)
        scale: Motion.reduced ? 1 : 0.96 + 0.04 * card.presence
        transformOrigin: Item.Top

        Accessible.role: Accessible.Button
        Accessible.name: i18nc("@info:whatsthis %1 is the kind of answer, %2 the result, %3 how it was read", "%1: %2, %3. Copy",
                               card.answers.title, card.answers.result, card.answers.detail)
        Accessible.onPressAction: card.copy(-1)

        HoverHandler {
            id: hover
            cursorShape: Qt.PointingHandCursor
        }
        TapHandler {
            onTapped: card.copy(-1)
        }

        Column {
            id: content

            x: Tokens.spacing.l
            y: Tokens.spacing.m
            width: parent.width - Tokens.spacing.l * 2
            spacing: Tokens.spacing.xs

            Item {
                width: parent.width
                height: Math.max(title.implicitHeight, hint.height)
                Text {
                    id: title
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - hint.width - Tokens.spacing.m
                    text: card.answers.title
                    elide: Text.ElideRight
                    textFormat: Text.PlainText
                    color: Tokens.color.textSecondary
                    font.family: Tokens.font.family
                    font.pixelSize: Tokens.font.caption
                    font.weight: Tokens.font.medium
                }
                // How to copy, and that it was copied.
                Rectangle {
                    id: hint
                    readonly property bool done: card.copied > -2
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    width: hintText.implicitWidth + Tokens.spacing.m * 2
                    height: hintText.implicitHeight + Tokens.spacing.xxs * 2
                    radius: Tokens.radius.pill
                    color: done ? Tokens.color.accent : "transparent"
                    scale: done || Motion.reduced ? 1 : 0.96
                    Spring on scale {
                        preset: Motion.micro
                    }
                    Text {
                        id: hintText
                        anchors.centerIn: parent
                        text: hint.done ? i18nc("@info the answer is on the clipboard", "✓ Copied")
                            : card.current ? i18nc("@info the key that copies the answer", "↵ Copy")
                            : i18nc("@info", "Click to copy")
                        textFormat: Text.PlainText
                        color: hint.done ? Tokens.color.textOnAccent : Tokens.color.textSecondary
                        font.family: Tokens.font.family
                        font.pixelSize: Tokens.font.caption
                        font.weight: Tokens.font.medium
                        Accessible.role: Accessible.AlertMessage
                        Accessible.name: text
                        Accessible.ignored: !hint.done
                    }
                }
            }
            Text {
                width: parent.width
                text: card.answers.result
                textFormat: Text.PlainText
                fontSizeMode: Text.HorizontalFit
                minimumPixelSize: Tokens.font.title
                elide: Text.ElideRight
                color: Tokens.color.text
                font.family: Tokens.font.displayFamily
                font.pixelSize: Tokens.font.largeTitle
                font.weight: Tokens.font.semibold
            }
            Text {
                width: parent.width
                text: card.answers.detail
                textFormat: Text.PlainText
                elide: Text.ElideMiddle
                color: Tokens.color.textSecondary
                font.family: Tokens.font.textFamily
                font.pixelSize: Tokens.font.label
            }
            Flow {
                width: parent.width
                topPadding: Tokens.spacing.xs
                spacing: Tokens.spacing.xs
                visible: chips.count > 0

                Repeater {
                    id: chips
                    // By number, so a chip stays while its words change.
                    model: card.answers.alternatives.length
                    delegate: Rectangle {
                        id: chip
                        required property int index
                        readonly property string label: card.answers.alternatives[index] ?? ""
                        readonly property bool chosen: card.current && card.selected === index
                        width: chipText.implicitWidth + Tokens.spacing.m * 2
                        height: chipText.implicitHeight + Tokens.spacing.xs * 2
                        radius: Tokens.radius.pill
                        color: chosen || card.copied === index ? Tokens.color.selectionTint
                            : chipHover.hovered ? Tokens.color.controlPressed : Tokens.color.controlHover
                        border.width: chosen ? 1 : 0
                        border.color: Tokens.color.accent
                        scale: chipTap.pressed && !Motion.reduced ? 0.94 : 1
                        Spring on scale {
                            preset: Motion.micro
                        }
                        Accessible.role: Accessible.Button
                        Accessible.name: i18nc("@action:button %1 is a value", "Copy %1", label)
                        Accessible.onPressAction: card.copy(index)
                        HoverHandler {
                            id: chipHover
                            cursorShape: Qt.PointingHandCursor
                        }
                        TapHandler {
                            id: chipTap
                            // The card under the chip does not copy too.
                            gesturePolicy: TapHandler.ReleaseWithinBounds
                            onTapped: card.copy(chip.index)
                        }
                        Text {
                            id: chipText
                            anchors.centerIn: parent
                            text: chip.label
                            textFormat: Text.PlainText
                            color: Tokens.color.text
                            font.family: Tokens.font.family
                            font.pixelSize: Tokens.font.caption
                            font.weight: Tokens.font.medium
                        }
                    }
                }
            }
        }
    }
}
