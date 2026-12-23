// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

// A choice of one among a few (Light or Dark, Full / Reduced / Minimal,
// Left or Right), as plain words side by side (ADR-0981, in place of the
// filled track of ADR-0304). The chosen one is in the full text colour,
// heavier, with a line in the accent under it that slides to a new choice;
// the others are fainter. Left and Right move the choice; every segment is
// a radio button for screen readers.
//
//     SegmentedControl {
//         model: [i18n("Light"), i18n("Dark")]
//         currentIndex: Appearance.darkTheme ? 1 : 0
//         onActivated: index => Appearance.setDarkTheme(index === 1)
//     }
FocusScope {
    id: control

    // The labels of the choices.
    property var model: []
    property int currentIndex: -1
    // An accessible name for the whole choice.
    property string accessibleName: ""

    // The user picked a choice (currentIndex is not changed here: bind it
    // to the setting the choice writes).
    signal activated(int index)

    // The last word ends where the control does, in line with what is above
    // and under it; its hit area goes on a little further.
    implicitWidth: segments.implicitWidth - wordInset
    implicitHeight: 30
    activeFocusOnTab: true

    Accessible.role: Accessible.Grouping
    Accessible.name: accessibleName

    Keys.onLeftPressed: if (currentIndex > 0) activated(currentIndex - 1)
    Keys.onRightPressed: if (currentIndex < model.length - 1) activated(currentIndex + 1)

    // Only the keyboard's focus draws anything around the choice.
    Rectangle {
        anchors.fill: parent
        radius: Tokens.radius.control
        color: "transparent"
        border.width: control.activeFocus ? 2 : 0
        border.color: Tokens.color.focusRing
    }

    property Item chosenSegment: null
    readonly property int wordInset: Tokens.spacing.m

    // The line under the choice, which slides between the segments.
    SlidingHighlight {
        target: control.chosenSegment && control.chosenSegment.chosen ? control.chosenSegment : null
        targetOffset: segments.x
        // As wide as the word, not as its hit area.
        x: target ? target.x + targetOffset + control.wordInset : 0
        width: target ? target.width - control.wordInset * 2 : 0
        y: control.height - height - 3
        height: 2
        radius: 1
        color: Tokens.color.accent
    }

    Row {
        id: segments
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        spacing: 0

        Repeater {
            model: control.model
            delegate: AbstractButton {
                id: segment

                required property int index
                required property var modelData
                readonly property bool chosen: index === control.currentIndex
                onChosenChanged: if (chosen) control.chosenSegment = segment
                Component.onCompleted: if (chosen) control.chosenSegment = segment

                // Room for the heavier word too, so nothing moves on a choice.
                width: Math.ceil(heavy.advanceWidth) + control.wordInset * 2
                height: control.height - 4
                text: modelData
                hoverEnabled: true
                focusPolicy: Qt.NoFocus
                checkable: true
                checked: chosen

                Accessible.role: Accessible.RadioButton
                Accessible.name: text
                Accessible.checked: chosen
                Accessible.onPressAction: control.activated(index)
                onClicked: control.activated(index)

                background: Rectangle {
                    radius: Tokens.radius.row
                    color: !segment.chosen && segment.hovered ? Tokens.color.controlHover : "transparent"
                    Behavior on color {
                        ColorAnimation {
                            duration: Tokens.motion.fast
                        }
                    }
                }
                TextMetrics {
                    id: heavy
                    text: segment.text
                    font.family: Tokens.font.family
                    font.pixelSize: Tokens.font.body
                    font.weight: Tokens.font.semibold
                }
                Give {
                    id: give
                    pressed: segment.down
                }
                contentItem: Text {
                    id: label
                    scale: give.value
                    Behavior on color {
                        ColorAnimation {
                            duration: Tokens.motion.fast
                        }
                    }
                    text: segment.text
                    textFormat: Text.PlainText
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                    color: segment.chosen || segment.hovered ? Tokens.color.text : Tokens.color.textSecondary
                    font.family: Tokens.font.family
                    font.pixelSize: Tokens.font.body
                    font.weight: segment.chosen ? Tokens.font.semibold : Tokens.font.regular
                }
            }
        }
    }
}
