// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

// A choice of one among a few (Light or Dark, Full / Reduced / Minimal,
// Left or Right), as one rounded track with a segment per choice
// (ADR-0304). The chosen segment is filled with the accent and its text
// is the text on the accent, in the light and the dark theme alike, so it
// never reads as the flatter one. Left and Right move the choice;
// every segment is a radio button for screen readers.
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

    implicitWidth: segments.implicitWidth + 4
    implicitHeight: 30
    activeFocusOnTab: true

    Accessible.role: Accessible.Grouping
    Accessible.name: accessibleName

    Keys.onLeftPressed: if (currentIndex > 0) activated(currentIndex - 1)
    Keys.onRightPressed: if (currentIndex < model.length - 1) activated(currentIndex + 1)

    // The track.
    Rectangle {
        anchors.fill: parent
        radius: height / 2
        color: Tokens.color.control
        border.width: control.activeFocus ? 2 : 0
        border.color: Tokens.color.focusRing
    }

    property Item chosenSegment: null

    // One fill for the choice, which slides between the segments.
    SlidingHighlight {
        target: control.chosenSegment && control.chosenSegment.chosen ? control.chosenSegment : null
        targetOffset: segments.x
        transform: Translate {
            y: segments.y
        }
        radius: height / 2
        color: Tokens.color.accent
    }

    Row {
        id: segments
        anchors.centerIn: parent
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

                width: Math.max(64, label.implicitWidth + 24)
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
                    radius: height / 2
                    color: !segment.chosen && segment.hovered ? Tokens.color.controlHover : "transparent"
                    Behavior on color {
                        ColorAnimation {
                            duration: Tokens.motion.fast
                        }
                    }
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
                    color: segment.chosen ? Tokens.color.textOnAccent : Tokens.color.text
                    font.family: Tokens.font.family
                    font.pixelSize: Tokens.font.body
                    font.weight: segment.chosen ? Tokens.font.medium : Tokens.font.regular
                }
            }
        }
    }
}
