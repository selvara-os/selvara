/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Window

import org.@DISTRO_ID@.design

Window {
    id: root

    readonly property int keyHeight: Tokens.spacing.huge
    readonly property int gap: Tokens.spacing.xs
    readonly property int padding: Tokens.spacing.s
    // Fifteen and a half keys of the largest size.
    readonly property int widest: (Tokens.spacing.huge + Tokens.spacing.xl) * 15
    readonly property int panelHeight: 5 * keyHeight + 4 * gap + 2 * padding
        + (keyboard.canType ? 0 : Tokens.spacing.xxl)

    width: widest
    height: panelHeight + 2 * Tokens.spacing.s
    visible: false
    color: "transparent"
    flags: Qt.FramelessWindowHint | Qt.WindowDoesNotAcceptFocus
    title: i18nc("@title:window", "On-Screen Keyboard")

    // Only the panel takes the pointer: beside it, clicks reach the desktop.
    function updateMask() {
        keyboard.setInputArea(root, Qt.rect(panel.x, Tokens.spacing.s, panel.width, panel.height));
    }
    onWidthChanged: updateMask()
    onVisibleChanged: updateMask()

    property real progress: keyboard.shown ? 1 : 0
    Spring on progress {
        preset: Motion.snappy
        reduced: Spring.Fade
    }
    onProgressChanged: if (!keyboard.shown && progress <= 0.005) visible = false

    WindowBlur {
        window: root
        active: keyboard.shown && Tokens.glass.blur
        // A cross of two rectangles leaves the rounded corners clear.
        areas: [
            Qt.rect(panel.x + Tokens.radius.panel, Tokens.spacing.s, panel.width - 2 * Tokens.radius.panel, panel.height),
            Qt.rect(panel.x, Tokens.spacing.s + Tokens.radius.panel, panel.width, panel.height - 2 * Tokens.radius.panel)
        ]
    }

    Glass {
        id: panel
        width: Math.min(root.widest, root.width - 2 * Tokens.spacing.s)
        height: root.panelHeight
        x: Math.round((root.width - width) / 2)
        y: Tokens.spacing.s + (Motion.reduced ? 0 : Math.round((1 - root.progress) * root.height))
        opacity: Motion.reduced ? root.progress : 1
        onWidthChanged: root.updateMask()

        Accessible.role: Accessible.Pane
        Accessible.name: root.title

        // A press between two keys goes nowhere.
        MouseArea {
            anchors.fill: parent
        }

        Column {
            anchors.fill: parent
            anchors.margins: root.padding
            spacing: root.gap

            Text {
                visible: !keyboard.canType
                width: parent.width
                height: Tokens.spacing.xxl - root.gap
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                elide: Text.ElideRight
                color: Tokens.color.text
                font.family: Tokens.font.family
                font.pixelSize: Tokens.font.body
                text: i18nc("@info", "The keyboard cannot type right now. Restart the computer and try again.")
            }

            Repeater {
                // The keys are made anew each time: a key held while the
                // keyboard hid never saw its release, and would ignore the
                // next tap.
                model: root.visible ? keyboard.rows : []
                Row {
                    id: row
                    required property var modelData
                    readonly property real units: modelData.reduce((sum, key) => sum + key.span, 0)
                    readonly property real unit: (parent.width - (modelData.length - 1) * spacing) / units
                    spacing: root.gap
                    Repeater {
                        model: row.modelData
                        Key {
                            required property var modelData
                            code: modelData.code
                            modifier: modelData.modifier
                            width: modelData.span * row.unit
                            height: root.keyHeight
                        }
                    }
                }
            }
        }
    }
}
