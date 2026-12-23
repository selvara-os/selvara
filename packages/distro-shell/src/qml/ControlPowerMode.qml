/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Layouts
import QtQuick.Controls


import org.@DISTRO_ID@.design

import ShellPrivate

// The power mode in the Control Center (ADR-0945): one small row, the name of
// the mode in use on the left and a pill of icons on the right (a leaf, a
// balance, a bolt: whichever the daemon offers). The highlight slides to the
// new choice, its icon pops and sways, the name crossfades. What the mode does
// is the tooltip and the accessible description. The mode is read from and
// written to the daemon (PowerProfile), so a change made anywhere else shows
// here at once.
ColumnLayout {
    id: control

    // Room beside the name, for the corner of the editor.
    property int titleInset: 0

    // The ids of the modes. The list is only replaced when one changes, so
    // the pill is not built again (and its highlight does not start over)
    // each time the daemon speaks.
    property var ids: []
    readonly property var entries: PowerProfile.profiles
    readonly property var current: PowerProfile.currentIndex >= 0 ? entries[PowerProfile.currentIndex] : null
    // Power saver slows a computer that has no battery to save.
    readonly property bool pointlessSaver: PowerProfile.profile === "power-saver" && !BatteryStatus.present

    function syncIds() {
        const next = entries.map(entry => entry.id);
        if (next.join("|") !== ids.join("|"))
            ids = next;
    }
    Component.onCompleted: syncIds()
    Connections {
        target: PowerProfile
        function onChanged() {
            control.syncIds();
        }
    }

    spacing: 0

    RowLayout {
        Layout.fillWidth: true
        Layout.leftMargin: Tokens.spacing.xs + control.titleInset
        Layout.rightMargin: Tokens.spacing.xs
        spacing: Tokens.spacing.s

        // The name of the mode in use, crossfading when it changes.
        Item {
            Layout.fillWidth: true
            Layout.preferredHeight: 36
            clip: true

            Text {
                id: nameText
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width
                property string shown: control.current ? control.current.name : ""
                text: shown
                textFormat: Text.PlainText
                elide: Text.ElideRight
                color: Tokens.color.text
                font.family: Tokens.font.family
                font.pixelSize: Tokens.font.body
                font.weight: Tokens.font.medium
                Accessible.ignored: true
                onShownChanged: swap.restart()
                SequentialAnimation {
                    id: swap
                    NumberAnimation { target: nameText; property: "opacity"; to: 0; duration: Tokens.motion.fast / 2 }
                    ScriptAction { script: nameText.text = nameText.shown }
                    ParallelAnimation {
                        NumberAnimation { target: nameText; property: "opacity"; to: 1; duration: Tokens.motion.fast }
                        NumberAnimation { target: nameText; property: "anchors.verticalCenterOffset"; from: 6; to: 0; duration: Tokens.motion.fast; easing.type: Easing.OutCubic }
                    }
                }
            }
        }

        FocusScope {
            id: choice
            objectName: "powerModeChoice"
            property Item chosenSegment: null
            implicitWidth: pill.implicitWidth + 4
            implicitHeight: 36
            activeFocusOnTab: true

            Accessible.role: Accessible.Grouping
            Accessible.name: i18nc("@label accessible name of the power mode choice", "Power mode")
            Accessible.description: control.current ? control.current.effect : ""

            Keys.onLeftPressed: if (PowerProfile.currentIndex > 0) PowerProfile.setProfile(control.ids[PowerProfile.currentIndex - 1])
            Keys.onRightPressed: if (PowerProfile.currentIndex < control.ids.length - 1) PowerProfile.setProfile(control.ids[PowerProfile.currentIndex + 1])

            Rectangle {
                anchors.fill: parent
                radius: Tokens.radius.control
                color: "transparent"
                border.width: choice.activeFocus ? 2 : 0
                border.color: Tokens.color.focusRing
            }

            SlidingHighlight {
                target: choice.chosenSegment && choice.chosenSegment.chosen ? choice.chosenSegment : null
                targetOffset: pill.x
                // A line under the symbol in use, as in every other choice.
                x: target ? target.x + targetOffset + Tokens.spacing.m : 0
                width: target ? target.width - Tokens.spacing.m * 2 : 0
                y: choice.height - height - 1
                height: 2
                radius: 1
                color: Tokens.color.accent
            }

            Row {
                id: pill
                anchors.centerIn: parent
                spacing: 0

                Repeater {
                    model: control.ids
                    delegate: AbstractButton {
                        id: segment

                        required property int index
                        required property string modelData
                        readonly property bool chosen: index === PowerProfile.currentIndex
                        readonly property var entry: control.entries[index]
                        onChosenChanged: {
                            if (chosen) {
                                choice.chosenSegment = segment;
                                pop.restart();
                            }
                        }
                        Component.onCompleted: if (chosen) choice.chosenSegment = segment

                        width: 44
                        height: choice.height - 4
                        hoverEnabled: true
                        focusPolicy: Qt.NoFocus
                        checkable: true
                        checked: chosen
                        text: entry ? entry.name : ""

                        Accessible.role: Accessible.RadioButton
                        Accessible.name: text
                        Accessible.description: entry ? entry.effect : ""
                        Accessible.checked: chosen
                        Accessible.onPressAction: PowerProfile.setProfile(modelData)
                        onClicked: PowerProfile.setProfile(modelData)

                        ToolTip.visible: hovered && entry !== undefined
                        ToolTip.delay: 500
                        ToolTip.text: entry ? entry.name + ": " + entry.effect : ""

                        background: Rectangle {
                            radius: Tokens.radius.row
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
                        contentItem: Item {
                            PowerModeGlyph {
                                id: glyph
                                anchors.centerIn: parent
                                width: 18
                                height: 18
                                mode: segment.modelData
                                color: segment.chosen || segment.hovered ? Tokens.color.text : Tokens.color.textSecondary
                                scale: give.value * (segment.hovered && !segment.chosen ? 1.12 : 1)
                                Behavior on scale {
                                    NumberAnimation { duration: Tokens.motion.fast; easing.type: Easing.OutBack }
                                }
                                Behavior on color {
                                    ColorAnimation { duration: Tokens.motion.fast }
                                }
                            }
                            // The chosen icon pops and sways: a leaf rocks, a
                            // balance tips, a bolt snaps.
                            SequentialAnimation {
                                id: pop
                                ParallelAnimation {
                                    NumberAnimation { target: glyph; property: "scale"; to: 1.4; duration: Tokens.motion.fast / 2; easing.type: Easing.OutCubic }
                                    NumberAnimation { target: glyph; property: "rotation"; to: segment.modelData === "performance" ? 0 : -16; duration: Tokens.motion.fast / 2 }
                                }
                                ParallelAnimation {
                                    NumberAnimation { target: glyph; property: "scale"; to: 1; duration: Tokens.motion.normal; easing.type: Easing.OutBack }
                                    NumberAnimation { target: glyph; property: "rotation"; to: 0; duration: Tokens.motion.normal; easing.type: Easing.OutElastic }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // A note, only when there is one: Power saver on a computer with no
    // battery, Performance held back, a change that did not work. It grows in
    // (the controls below slide down with it), fades and slides up, and the
    // same way out; the words stay while it leaves.
    Item {
        id: noteBox
        objectName: "powerModeNote"
        readonly property string note: PowerProfile.failed ? i18nc("@info:status the power mode could not be changed", "The power mode could not be changed. Try again.")
            : control.pointlessSaver ? i18nc("@info:status Power saver on a computer with no battery", "This computer has no battery, so Power saver only makes it slower.")
            : PowerProfile.profile === "performance" ? PowerProfile.performanceNote
            : ""
        property string shownText: ""
        // Only a change that did not work is a warning; the rest is
        // information.
        property bool shownWarning: false
        readonly property bool showing: note.length > 0
        onNoteChanged: if (note.length > 0) {
            shownText = note;
            shownWarning = PowerProfile.failed;
        }

        Layout.fillWidth: true
        Layout.leftMargin: Tokens.spacing.xs
        Layout.rightMargin: Tokens.spacing.xs
        Layout.preferredHeight: showing ? noteText.implicitHeight + Tokens.spacing.xs : 0
        clip: true
        visible: Layout.preferredHeight > 0.5 || opacity > 0.01
        opacity: showing ? 1 : 0

        Behavior on Layout.preferredHeight {
            NumberAnimation { duration: Tokens.motion.normal; easing.type: Easing.OutCubic }
        }
        Behavior on opacity {
            NumberAnimation { duration: Tokens.motion.normal; easing.type: Easing.OutCubic }
        }

        Text {
            id: noteText
            width: parent.width
            y: noteBox.showing ? Tokens.spacing.xs / 2 : -Tokens.spacing.s
            Behavior on y {
                NumberAnimation { duration: Tokens.motion.normal; easing.type: Easing.OutBack }
            }
            text: noteBox.shownText
            textFormat: Text.PlainText
            wrapMode: Text.WordWrap
            horizontalAlignment: Text.AlignHCenter
            color: noteBox.shownWarning ? Tokens.color.warning : Tokens.color.textSecondary
            font.family: Tokens.font.textFamily
            font.pixelSize: Tokens.font.caption
            Accessible.role: Accessible.StaticText
            Accessible.name: noteBox.note
        }
    }
}
