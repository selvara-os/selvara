/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts

import org.kde.kirigami as Kirigami

import org.@DISTRO_ID@.design

import ShellPrivate

// The charge of what the computer powers and what it talks to (Nightly 3,
// Block 3, item 5): the laptop's own battery from BatteryStatus, and every
// device that reports a level: Bluetooth devices from DesktopWidgets, and
// what UPower lists (a mouse on a receiver, a keyboard, a controller, a
// headset, a phone) from PowerDevices (ADR-0937). Nothing here polls: each
// source says when something changed.
Item {
    id: root

    // Set by WidgetLayer.qml; do not rename.
    property string widgetId: ""
    property var settings: ({})            // plain object of strings, possibly empty
    signal settingChanged(string key, string value)

    readonly property bool showNames: setting("names", "1") === "1"

    // The devices that report a level, the one that runs out first at the
    // top, and the five of them the widget has room for.
    property var devices: []
    // What BlueZ reports, kept between two changes of the other sources.
    property var bluetooth: []
    readonly property var shownDevices: devices.slice(0, 5)
    readonly property int hiddenDevices: Math.max(0, devices.length - 5)
    readonly property bool any: BatteryStatus.present || devices.length > 0
    // The width of the battery drawn in front of every row.
    readonly property int glyphWidth: 26

    function setting(name, fallback) {
        return settings && settings[name] !== undefined && settings[name] !== "" ? settings[name] : fallback;
    }

    // The rows of this widget's right-click menu: [{ text, checkable, checked, enabled, children: [rows], run: function }]
    function settingsRows() {
        return [
            { text: i18nc("@action:inmenu", "Show Device Names"), checkable: true, checked: showNames,
                run: () => settingChanged("names", showNames ? "0" : "1") }
        ];
    }

    function readBluetooth() {
        bluetooth = DesktopWidgets.bluetoothBatteries();
        readDevices();
    }
    function readDevices() {
        devices = PowerDevices.combine(bluetooth);
    }
    // A device always has a name: its own, or its kind.
    function nameOf(device) {
        return device && device.name ? device.name : i18nc("@info a device that reports no name", "Device");
    }
    // What a screen reader says for one device: "Headphones, headset, about
    // 70 percent" when the level comes in steps.
    function spokenFor(device) {
        const name = root.nameOf(device);
        const kind = device.kindName && device.kindName !== name ? i18nc("@info:whatsthis accessible name, %1 device name, %2 its kind", "%1, %2", name, device.kindName) : name;
        const spoken = device.charging ? i18nc("@info:whatsthis accessible name, %1 device and kind, charging", "%1, charging", kind) : kind;
        return device.coarse
            ? i18nc("@info:whatsthis accessible name, %1 device name, %2 percent reported in steps", "%1, about %2 percent", spoken, device.percent)
            : i18nc("@info:whatsthis accessible name, %1 device name, %2 percent", "%1, %2 percent", spoken, device.percent);
    }
    function percentText(percent, coarse) {
        if (percent < 0)
            return "—";
        // A level the device reports in steps keeps the mark of that: it is
        // never rounded again here.
        return coarse ? i18nc("@info:status battery percentage, a level the device reports in steps", "~%1%", percent)
                      : i18nc("@info:status battery percentage", "%1%", percent);
    }
    function spokenLaptop() {
        if (BatteryStatus.percent < 0)
            return i18nc("@info:whatsthis accessible name", "Laptop battery, level not reported");
        return BatteryStatus.charging
            ? i18nc("@info:whatsthis accessible name, %1 percent", "Laptop battery, %1 percent, charging", BatteryStatus.percent)
            : i18nc("@info:whatsthis accessible name, %1 percent", "Laptop battery, %1 percent", BatteryStatus.percent);
    }

    Component.onCompleted: readBluetooth()
    Connections {
        target: BluetoothBatteries
        function onChanged() {
            root.readBluetooth();
        }
    }
    Connections {
        target: PowerDevices
        function onChanged() {
            root.readDevices();
        }
    }

    Accessible.role: Accessible.Grouping
    Accessible.name: i18nc("@info:whatsthis accessible name", "Batteries")

    // One charge: the battery filled to its level, a name when there is one,
    // the letters while it charges, and the level in numbers.
    component Reading: RowLayout {
        id: reading

        property string title: ""
        property string note: ""
        property int percent: -1
        property bool coarse: false
        property bool charging: false
        // The symbol of the kind of device (a mouse, a headset), if any.
        property string icon: ""
        property string spoken: ""

        spacing: Tokens.spacing.s

        Accessible.role: Accessible.StaticText
        Accessible.name: reading.spoken

        Item {
            Layout.alignment: Qt.AlignVCenter
            implicitWidth: root.glyphWidth
            implicitHeight: 13

            // The body of the battery, filled to the level.
            Rectangle {
                id: body

                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width - 4
                height: parent.height
                radius: 3
                color: Tokens.color.control

                Rectangle {
                    anchors.left: parent.left
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    anchors.margins: 2
                    width: Math.max(0, (body.width - Tokens.spacing.xs) * Math.max(0, Math.min(1, reading.percent / 100)))
                    radius: 2
                    color: reading.charging ? Tokens.color.accent
                        : reading.percent >= 0 && reading.percent < 20 ? Tokens.color.destructive
                        : Tokens.color.textSecondary
                }
            }
            // Its nub.
            Rectangle {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                width: 3
                height: parent.height * 0.42
                radius: 2
                color: Tokens.color.control
            }
        }

        Kirigami.Icon {
            Layout.alignment: Qt.AlignVCenter
            implicitWidth: Tokens.size.iconSmall
            implicitHeight: Tokens.size.iconSmall
            visible: reading.icon.length > 0
            source: reading.icon
            fallback: "preferences-desktop-peripherals"
            Accessible.ignored: true
        }

        // The name, or the room the name would take, so the level stays at
        // the right edge when names are off.
        Text {
            Layout.fillWidth: true
            text: root.showNames ? reading.title : ""
            textFormat: Text.PlainText
            elide: Text.ElideRight
            color: Tokens.color.text
            font.family: Tokens.font.family
            font.pixelSize: Tokens.font.footnote
        }
        Text {
            visible: reading.note.length > 0
            text: reading.note
            textFormat: Text.PlainText
            color: Tokens.color.textSecondary
            font.family: Tokens.font.family
            font.pixelSize: Tokens.font.footnote
        }
        Text {
            text: root.percentText(reading.percent, reading.coarse)
            textFormat: Text.PlainText
            color: Tokens.color.text
            horizontalAlignment: Text.AlignRight
            font.family: Tokens.font.data
            font.features: Tokens.font.tabular
            font.pixelSize: Tokens.font.footnote
        }
    }

    // The laptop's battery alone is said large.
    readonly property bool alone: BatteryStatus.present && devices.length === 0

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: Tokens.spacing.m
        spacing: Tokens.spacing.s
        visible: root.any

        WidgetHeader {
            Layout.fillWidth: true
            iconName: "battery-symbolic"
            title: i18nc("@title widget name", "Batteries")
        }

        ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            visible: root.alone
            spacing: Tokens.spacing.xs
            Accessible.role: Accessible.StaticText
            Accessible.name: root.spokenLaptop()

            Text {
                Layout.fillWidth: true
                Layout.fillHeight: true
                verticalAlignment: Text.AlignVCenter
                text: root.percentText(BatteryStatus.percent, false)
                textFormat: Text.PlainText
                color: Tokens.color.text
                font.family: Tokens.font.data
                font.features: Tokens.font.tabular
                font.pixelSize: Math.max(Tokens.font.largeTitle, Math.min(Tokens.font.display, Math.round(root.height * 0.28)))
                font.weight: Tokens.font.light
            }
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: Tokens.spacing.s
                radius: height / 2
                color: Tokens.color.control
                Rectangle {
                    width: parent.width * Math.max(0, Math.min(1, BatteryStatus.percent / 100))
                    height: parent.height
                    radius: height / 2
                    color: !BatteryStatus.charging && BatteryStatus.percent >= 0 && BatteryStatus.percent < 20 ? Tokens.color.destructive : Tokens.color.accent
                }
            }
            Text {
                Layout.fillWidth: true
                text: BatteryStatus.charging ? i18nc("@info:status battery", "Charging")
                    : BatteryStatus.pluggedIn ? i18nc("@info:status battery", "Plugged in")
                    : BatteryStatus.timeText
                visible: text.length > 0
                textFormat: Text.PlainText
                elide: Text.ElideRight
                color: Tokens.color.textSecondary
                font.family: Tokens.font.textFamily
                font.pixelSize: Tokens.font.caption
            }
        }

        Reading {
            Layout.fillWidth: true
            visible: BatteryStatus.present && !root.alone
            title: i18nc("@info the battery of this computer", "This computer")
            percent: BatteryStatus.percent
            charging: BatteryStatus.charging
            note: BatteryStatus.charging ? i18nc("@info:status battery", "Charging") : ""
            spoken: root.spokenLaptop()
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.topMargin: Tokens.spacing.xxs
            Layout.bottomMargin: Tokens.spacing.xxs
            visible: BatteryStatus.present && root.devices.length > 0
            implicitHeight: 1
            color: Tokens.color.separator
        }

        Repeater {
            model: root.shownDevices

            delegate: Reading {
                required property var modelData

                Layout.fillWidth: true
                title: root.nameOf(modelData)
                icon: modelData.icon || ""
                percent: modelData.percent
                charging: modelData.charging === true
                note: modelData.charging === true ? i18nc("@info:status battery", "Charging") : ""
                coarse: modelData.coarse === true
                spoken: root.spokenFor(modelData)
            }
        }

        Text {
            Layout.fillWidth: true
            Layout.leftMargin: root.glyphWidth + Tokens.spacing.s
            visible: root.hiddenDevices > 0
            text: i18nc("@info how many devices there are besides the ones shown, %1 count", "+%1 more", root.hiddenDevices)
            textFormat: Text.PlainText
            color: Tokens.color.textSecondary
            font.family: Tokens.font.family
            font.pixelSize: Tokens.font.caption
        }

        Item {
            Layout.fillHeight: true
            visible: !root.alone
        }
    }

    // Nothing to show: what will appear here, and why it may not.
    WidgetState {
        anchors.fill: parent
        visible: !root.any
        iconName: "battery-symbolic"
        title: i18nc("@info:status", "No batteries")
        hint: i18nc("@info", "Mice, keyboards, controllers, headsets and phones appear here when they report a level")
    }
}
