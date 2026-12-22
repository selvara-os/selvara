/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts

import org.@DISTRO_ID@.design

import ShellPrivate

// Keep Awake's page of the Control Center: what is left and how to change
// it, the lengths to choose from, a time of day, and whether the screen
// stays on too.
ColumnLayout {
    id: chooser

    property bool open: false
    property real listHeight: 0

    readonly property string title: i18nc("@title:window", "Keep Awake")
    readonly property bool switchVisible: true
    readonly property bool switchChecked: KeepAwake.active
    readonly property bool switchEnabled: true
    readonly property string settingsText: i18nc("@action:inmenu", "Energy Settings…")
    function setSwitch(checked) {
        KeepAwake.active = checked;
    }
    function openSettings() {
        SessionControl.openSettings("kcm_powerdevilprofilesconfig");
    }

    // The time of day offered: the next full hour but one.
    property int hour: (new Date().getHours() + 2) % 24
    property int minute: 0
    function twoDigits(value) {
        return (value < 10 ? "0" : "") + value;
    }

    spacing: Tokens.spacing.s

    // What is going on.
    ColumnLayout {
        Layout.fillWidth: true
        Layout.leftMargin: Tokens.spacing.xs
        Layout.rightMargin: Tokens.spacing.xs
        spacing: Tokens.spacing.xxs
        Text {
            Layout.fillWidth: true
            text: !KeepAwake.active ? i18nc("@info:status Keep Awake is off", "Off")
                : KeepAwake.timed ? i18nc("@info:status %1 a length of time such as 1 h 12 min", "%1 left", KeepAwake.remainingText)
                : i18nc("@info:status Keep Awake has no end", "Until you turn it off")
            textFormat: Text.PlainText
            wrapMode: Text.WordWrap
            color: Tokens.color.text
            font.family: Tokens.font.data
            font.features: Tokens.font.tabular
            font.pixelSize: Tokens.font.title
            font.weight: Tokens.font.medium
        }
        Text {
            Layout.fillWidth: true
            text: KeepAwake.failed ? i18nc("@info:status Keep Awake could not be turned on", "Did not work. Try again.")
                : KeepAwake.timed ? i18nc("@info %1 a time of day", "Ends at %1", KeepAwake.endText)
                : KeepAwake.active ? i18nc("@info", "The computer does not go to sleep on its own.")
                : i18nc("@info", "Choose how long the computer should stay awake.")
            textFormat: Text.PlainText
            wrapMode: Text.WordWrap
            color: KeepAwake.failed ? Tokens.color.destructiveText : Tokens.color.textSecondary
            font.family: Tokens.font.textFamily
            font.pixelSize: Tokens.font.caption
        }
    }
    RowLayout {
        Layout.fillWidth: true
        visible: KeepAwake.timed
        spacing: Tokens.spacing.s
        ShellButton {
            Layout.fillWidth: true
            Layout.preferredWidth: 1
            text: i18nc("@action:button make Keep Awake last longer", "+30 min")
            onClicked: KeepAwake.addTime(30 * 60)
        }
        ShellButton {
            Layout.fillWidth: true
            Layout.preferredWidth: 1
            text: i18nc("@action:button stop Keep Awake", "Stop")
            onClicked: KeepAwake.stop()
        }
    }

    MenuSectionLabel {
        Layout.leftMargin: Tokens.spacing.xs
        text: i18nc("@title:group how long Keep Awake lasts", "Stay awake for")
    }
    GridLayout {
        Layout.fillWidth: true
        columns: 2
        rowSpacing: Tokens.spacing.s
        columnSpacing: Tokens.spacing.s
        Repeater {
            model: [
                { seconds: 15 * 60, text: i18nc("@action:button a length of time", "15 minutes") },
                { seconds: 60 * 60, text: i18nc("@action:button a length of time", "1 hour") },
                { seconds: 2 * 60 * 60, text: i18nc("@action:button a length of time", "2 hours") },
                { seconds: 0, text: i18nc("@action:button Keep Awake with no end", "Until I turn it off") }
            ]
            delegate: ShellButton {
                required property var modelData
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                Layout.preferredHeight: Tokens.size.fieldHeight
                text: modelData.text
                chosen: KeepAwake.active && (modelData.seconds === 0 ? !KeepAwake.timed : KeepAwake.timed && KeepAwake.total === modelData.seconds)
                onClicked: KeepAwake.startFor(modelData.seconds)
            }
        }
    }

    RowLayout {
        Layout.fillWidth: true
        Layout.leftMargin: Tokens.spacing.xs
        spacing: Tokens.spacing.xs
        Text {
            Layout.fillWidth: true
            text: i18nc("@label before a time of day", "Until")
            textFormat: Text.PlainText
            elide: Text.ElideRight
            color: Tokens.color.text
            font.family: Tokens.font.family
            font.pixelSize: Tokens.font.label
        }
        QQC2.SpinBox {
            Layout.preferredWidth: Tokens.spacing.huge * 2
            from: 0
            to: 23
            wrap: true
            editable: true
            value: chooser.hour
            textFromValue: value => chooser.twoDigits(value)
            Accessible.name: i18nc("@label:spinbox", "Hour")
            onValueModified: chooser.hour = value
        }
        QQC2.SpinBox {
            Layout.preferredWidth: Tokens.spacing.huge * 2
            from: 0
            to: 59
            stepSize: 5
            wrap: true
            editable: true
            value: chooser.minute
            textFromValue: value => chooser.twoDigits(value)
            Accessible.name: i18nc("@label:spinbox", "Minute")
            onValueModified: chooser.minute = value
        }
        ShellButton {
            primary: true
            text: i18nc("@action:button start Keep Awake until the chosen time", "Start")
            label: i18nc("@action:button accessible name, %1 hours and %2 minutes of a time of day", "Stay awake until %1:%2", chooser.twoDigits(chooser.hour), chooser.twoDigits(chooser.minute))
            onClicked: KeepAwake.startUntil(chooser.hour, chooser.minute)
        }
    }
    Text {
        Layout.fillWidth: true
        Layout.leftMargin: Tokens.spacing.xs
        // Read again as the choice changes.
        visible: chooser.open && KeepAwake.isTomorrow(chooser.hour, chooser.minute)
        text: i18nc("@info the chosen time of day has passed today", "That is tomorrow.")
        textFormat: Text.PlainText
        color: Tokens.color.textSecondary
        font.family: Tokens.font.textFamily
        font.pixelSize: Tokens.font.caption
    }

    Rectangle {
        Layout.fillWidth: true
        implicitHeight: 1
        color: Tokens.color.separator
    }
    RowLayout {
        Layout.fillWidth: true
        Layout.leftMargin: Tokens.spacing.xs
        spacing: Tokens.spacing.s
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 0
            Text {
                Layout.fillWidth: true
                text: i18nc("@option:check", "Keep the screen on")
                textFormat: Text.PlainText
                wrapMode: Text.WordWrap
                color: Tokens.color.text
                font.family: Tokens.font.family
                font.pixelSize: Tokens.font.label
                font.weight: Tokens.font.medium
            }
            Text {
                Layout.fillWidth: true
                text: KeepAwake.keepScreenOn ? i18nc("@info", "The screen does not dim, turn off or lock.")
                    : i18nc("@info", "The screen can dim, turn off and lock. The computer stays awake.")
                textFormat: Text.PlainText
                wrapMode: Text.WordWrap
                color: Tokens.color.textSecondary
                font.family: Tokens.font.textFamily
                font.pixelSize: Tokens.font.caption
            }
        }
        QQC2.Switch {
            focusPolicy: Qt.StrongFocus
            checked: KeepAwake.keepScreenOn
            Accessible.name: i18nc("@option:check", "Keep the screen on")
            onToggled: KeepAwake.keepScreenOn = checked
        }
    }
    Text {
        Layout.fillWidth: true
        Layout.leftMargin: Tokens.spacing.xs
        visible: BatteryStatus.present
        text: i18nc("@info %1 percent of charge", "On battery, Keep Awake turns off by itself at %1%.", 15)
        textFormat: Text.PlainText
        wrapMode: Text.WordWrap
        color: Tokens.color.textSecondary
        font.family: Tokens.font.textFamily
        font.pixelSize: Tokens.font.caption
    }
}
