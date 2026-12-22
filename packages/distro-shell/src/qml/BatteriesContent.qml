/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Layouts

import org.kde.kirigami as Kirigami

import org.@DISTRO_ID@.design

import ShellPrivate

// The batteries page of the Control Center (ADR-0937): this computer's own
// battery, if it has one, and every device that reports a level (a mouse on
// a receiver, a keyboard, a controller, a headset, a phone), the one that
// runs out first at the top. The list is what the system already says
// (DeviceLevels); nothing is asked for while the page is closed.
ColumnLayout {
    id: content

    property bool open: false
    property real listHeight: 0

    readonly property string title: i18nc("@title:window the batteries of this computer and its devices", "Batteries")
    readonly property bool switchVisible: false
    readonly property bool switchChecked: false
    readonly property bool switchEnabled: false
    readonly property string settingsText: i18nc("@action:inmenu", "Power Settings…")
    function setSwitch(checked) {
    }
    function openSettings() {
        SessionControl.openSettings("kcm_powerdevilprofilesconfig");
    }

    readonly property DeviceLevels levels: DeviceLevels {}
    readonly property var devices: levels.list

    spacing: Tokens.spacing.m

    // One charge: the symbol, the name and what kind of device it is, the
    // battery and the level.
    component Reading: RowLayout {
        id: reading

        property string icon: ""
        property string name: ""
        property string note: ""
        property int percent: 0
        property bool coarse: false
        property bool charging: false
        property bool low: false
        property bool pluggedIn: false
        property string spoken: ""

        Layout.fillWidth: true
        Layout.leftMargin: Tokens.spacing.xs
        Layout.rightMargin: Tokens.spacing.xs
        spacing: Tokens.spacing.s

        Accessible.role: Accessible.StaticText
        Accessible.name: reading.spoken

        Kirigami.Icon {
            Layout.alignment: Qt.AlignVCenter
            implicitWidth: Tokens.size.iconMedium
            implicitHeight: Tokens.size.iconMedium
            source: reading.icon
            fallback: "preferences-desktop-peripherals"
            Accessible.ignored: true
        }
        ColumnLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.xxs
            Text {
                Layout.fillWidth: true
                text: reading.name
                textFormat: Text.PlainText
                elide: Text.ElideRight
                color: Tokens.color.text
                font.family: Tokens.font.family
                font.pixelSize: Tokens.font.label
                font.weight: Tokens.font.medium
                Accessible.ignored: true
            }
            Text {
                Layout.fillWidth: true
                visible: text.length > 0
                text: reading.note
                textFormat: Text.PlainText
                elide: Text.ElideRight
                color: reading.low ? Tokens.color.destructiveText : Tokens.color.textSecondary
                font.family: Tokens.font.textFamily
                font.pixelSize: Tokens.font.caption
                Accessible.ignored: true
            }
        }
        BatteryGlyph {
            Layout.alignment: Qt.AlignVCenter
            percent: reading.percent
            charging: reading.charging
            pluggedIn: reading.pluggedIn
            color: reading.low ? Tokens.color.destructiveText : Tokens.color.text
        }
        Text {
            Layout.alignment: Qt.AlignVCenter
            Layout.minimumWidth: Tokens.size.iconMedium
            horizontalAlignment: Text.AlignRight
            text: reading.coarse ? i18nc("@info:status battery percentage, a level the device reports in steps", "~%1%", reading.percent)
                : i18nc("@info:status battery percentage", "%1%", reading.percent)
            textFormat: Text.PlainText
            color: reading.low ? Tokens.color.destructiveText : Tokens.color.text
            font.family: Tokens.font.family
            font.pixelSize: Tokens.font.label
            font.features: Tokens.font.tabular
            Accessible.ignored: true
        }
    }

    Reading {
        visible: BatteryStatus.present
        icon: "battery-good-symbolic"
        name: i18nc("@info the battery of this computer", "This computer")
        note: BatteryStatus.charging ? i18nc("@info:status battery", "Charging")
            : BatteryStatus.pluggedIn ? i18nc("@info:status battery", "Plugged in")
            : BatteryStatus.timeText
        percent: BatteryStatus.percent
        charging: BatteryStatus.charging
        pluggedIn: BatteryStatus.pluggedIn
        low: !BatteryStatus.charging && BatteryStatus.percent <= IslandService.lowBatteryLevel
        spoken: BatteryStatus.description
    }

    Repeater {
        model: content.devices

        delegate: Reading {
            required property var modelData

            icon: modelData.icon || ""
            name: modelData.name
            note: modelData.charging ? i18nc("@info:status battery", "Charging")
                : modelData.low ? i18nc("@info:status a device's battery is almost empty", "Low, charge it soon")
                : modelData.kindName && modelData.kindName !== modelData.name ? modelData.kindName : ""
            percent: modelData.percent
            coarse: modelData.coarse === true
            charging: modelData.charging === true
            low: modelData.low === true
            spoken: (modelData.charging ? i18nc("@info:whatsthis accessible name, %1 device name, %2 percent, charging", "%1, %2 percent, charging", modelData.name, modelData.percent)
                : modelData.low ? i18nc("@info:whatsthis accessible name, %1 device name, %2 percent, almost empty", "%1, %2 percent, almost empty", modelData.name, modelData.percent)
                : modelData.coarse ? i18nc("@info:whatsthis accessible name, %1 device name, %2 percent reported in steps", "%1, about %2 percent", modelData.name, modelData.percent)
                : i18nc("@info:whatsthis accessible name, %1 device name, %2 percent", "%1, %2 percent", modelData.name, modelData.percent))
        }
    }

    // Nothing reports a level.
    Text {
        Layout.fillWidth: true
        Layout.leftMargin: Tokens.spacing.xs
        Layout.rightMargin: Tokens.spacing.xs
        visible: !BatteryStatus.present && content.devices.length === 0
        text: i18nc("@info:status no battery to show", "No battery found. A mouse, keyboard or headset appears here when it reports its level.")
        textFormat: Text.PlainText
        wrapMode: Text.WordWrap
        horizontalAlignment: Text.AlignHCenter
        color: Tokens.color.textSecondary
        font.family: Tokens.font.textFamily
        font.pixelSize: Tokens.font.caption
    }
}
