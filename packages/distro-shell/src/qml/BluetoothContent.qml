/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts

import org.kde.bluezqt as BluezQt

import org.@DISTRO_ID@.design

import ShellPrivate

// Bluetooth: the paired devices (a click connects or disconnects one, with
// its battery level when it reports one) and "Add Device" (searches for
// nearby devices, makes this computer visible to them and pairs the one
// chosen; a code to confirm is shown by the notification of the Bluetooth
// service). Backed by BluezQt. Used by the menu of the top bar
// (BluetoothPanel) and by the Control Center's page (ControlSubPage).
ColumnLayout {
    id: menu

    // Showing: networks and devices are searched for only then.
    property bool open: false
    property real listHeight: Tokens.size.statusMenuListHeight
    spacing: 0


    readonly property bool available: BluezQt.Manager.usableAdapter !== null || BluezQt.Manager.bluetoothBlocked
    readonly property bool on: BluezQt.Manager.bluetoothOperational
    // Paired devices, connected ones first.
    readonly property var paired: {
        const connected = [];
        const others = [];
        const devices = BluezQt.Manager.devices;
        for (let i = 0; i < devices.length; ++i) {
            const device = devices[i];
            if (device.paired) {
                (device.connected ? connected : others).push(device);
            }
        }
        return connected.concat(others);
    }
    // A device a connection was asked for and has not answered yet.
    property var pending: ({})

    // Add Device: the search is on and this computer is visible to others.
    property bool adding: false
    // The adapter the search was started on, and whether it was visible before.
    property var scanAdapter: null
    property bool wasVisible: false
    // The address of the device being paired, and the name of one that failed.
    property string pairing: ""
    property string failedName: ""
    // Devices found by the search that are not paired, with a name, the
    // strongest signal first.
    readonly property var nearby: {
        const found = [];
        const devices = BluezQt.Manager.devices;
        for (let i = 0; i < devices.length; ++i) {
            const device = devices[i];
            if (!device.paired && device.remoteName.length > 0) {
                found.push(device);
            }
        }
        return found.sort((a, b) => b.rssi - a.rssi);
    }

    function startAdding() {
        const adapter = BluezQt.Manager.usableAdapter;
        if (!adapter) {
            return;
        }
        scanAdapter = adapter;
        wasVisible = adapter.discoverable;
        failedName = "";
        adapter.discoverable = true;
        adapter.startDiscovery();
        adding = true;
    }

    function stopAdding() {
        if (scanAdapter) {
            scanAdapter.stopDiscovery();
            scanAdapter.discoverable = wasVisible;
            scanAdapter = null;
        }
        adding = false;
    }

    function pairDevice(device) {
        const name = device.name;
        failedName = "";
        pairing = device.address;
        device.pair().finished.connect(call => {
            menu.pairing = "";
            if (call.error !== 0) {
                menu.failedName = name;
                return;
            }
            device.trusted = true;
            device.connectToDevice();
            menu.stopAdding();
        });
    }

    function toggleDevice(device) {
        const call = device.connected ? device.disconnectFromDevice() : device.connectToDevice();
        const address = device.address;
        pending[address] = true;
        pendingChanged();
        call.finished.connect(() => {
            delete menu.pending[address];
            menu.pendingChanged();
        });
    }

    onOpenChanged: if (!open && adding) stopAdding()
    onOnChanged: if (!on && adding) stopAdding()
    Component.onDestruction: if (adding) stopAdding()

    readonly property string title: i18nc("@title:window", "Bluetooth")
    readonly property bool switchVisible: true
    readonly property bool switchChecked: on
    readonly property bool switchEnabled: available
    function setSwitch(checked) {
        BluezQt.Manager.bluetoothBlocked = !checked;
    }
    readonly property string settingsText: i18nc("@action:inmenu", "Bluetooth Settings…")
    function openSettings() {
        SessionControl.openSettings("kcm_bluetooth");
    }

    MenuSectionLabel {
        visible: menu.on && !menu.adding && menu.paired.length > 0
        text: i18nc("@title:group", "Devices")
    }
    Repeater {
        model: menu.on && !menu.adding ? menu.paired : []
        delegate: MenuItemRow {
            required property var modelData
            readonly property int reportedLevel: modelData.battery ? modelData.battery.percentage : -1
            // A phone or a headset reports in 10% steps: the level is
            // rounded down and shown with "~" (item 23).
            readonly property bool coarseLevel: reportedLevel >= 0 && BluetoothBatteries.coarse(modelData.address)
            readonly property int shownLevel: coarseLevel ? BluetoothBatteries.shownPercent(modelData.address, reportedLevel) : reportedLevel
            text: modelData.name
            iconName: modelData.icon ? modelData.icon + "-symbolic" : "@DISTRO_ID@-bluetooth-symbolic"
            fallbackIcon: "@DISTRO_ID@-bluetooth-symbolic"
            active: modelData.connected
            subtitle: menu.pending[modelData.address] ? (modelData.connected ? i18nc("@info:status", "Disconnecting…") : i18nc("@info:status", "Connecting…"))
                : modelData.connected ? i18nc("@info:status", "Connected") : ""
            trailingText: reportedLevel < 0 ? ""
                : coarseLevel ? i18nc("@info:status approximate battery level of a device, %1 is a percentage", "~%1%", shownLevel)
                : i18nc("@info:status battery level of a device", "%1%", shownLevel)
            onClicked: menu.toggleDevice(modelData)
        }
    }
    QQC2.Label {
        Layout.fillWidth: true
        Layout.leftMargin: Tokens.spacing.m
        Layout.rightMargin: Tokens.spacing.m
        Layout.topMargin: Tokens.spacing.xs
        Layout.bottomMargin: Tokens.spacing.xs
        visible: !menu.adding && (!menu.on || menu.paired.length === 0)
        text: !menu.available ? i18nc("@info:status", "No Bluetooth adapter was found.")
            : !menu.on ? i18nc("@info:status", "Bluetooth is off.")
            : i18nc("@info:status", "No devices yet. Choose Add Device to connect one.")
        wrapMode: Text.Wrap
        color: Tokens.color.textSecondary
        font.family: Tokens.font.family
        font.pixelSize: Tokens.font.footnote
    }

    MenuSeparator {
        visible: menu.on && !menu.adding
    }
    MenuRow {
        Layout.fillWidth: true
        visible: menu.on && !menu.adding
        iconName: "list-add-symbolic"
        text: i18nc("@action:inmenu", "Add Device…")
        onClicked: menu.startAdding()
    }

    // The search: nearby devices, one click pairs and connects.
    MenuSectionLabel {
        visible: menu.adding
        text: i18nc("@title:group", "Nearby devices")
    }
    Repeater {
        model: menu.adding ? menu.nearby : []
        delegate: MenuItemRow {
            required property var modelData
            text: modelData.name
            iconName: modelData.icon ? modelData.icon + "-symbolic" : "@DISTRO_ID@-bluetooth-symbolic"
            fallbackIcon: "@DISTRO_ID@-bluetooth-symbolic"
            subtitle: menu.pairing === modelData.address ? i18nc("@info:status", "Pairing… Confirm the code if one appears.") : ""
            enabled: menu.pairing.length === 0
            onClicked: menu.pairDevice(modelData)
        }
    }
    QQC2.Label {
        Layout.fillWidth: true
        Layout.leftMargin: Tokens.spacing.m
        Layout.rightMargin: Tokens.spacing.m
        Layout.topMargin: Tokens.spacing.xs
        Layout.bottomMargin: Tokens.spacing.xs
        visible: menu.adding
        text: (menu.nearby.length === 0 ? i18nc("@info:status", "Searching for devices… Switch your device on and put it in pairing mode.") : i18nc("@info:status", "Choose your device to pair it."))
            + "\n" + i18nc("@info:status %1 is the name of this computer", "To connect from your phone, look for “%1” in its Bluetooth settings.", menu.scanAdapter ? menu.scanAdapter.name : "")
        wrapMode: Text.Wrap
        color: Tokens.color.textSecondary
        font.family: Tokens.font.family
        font.pixelSize: Tokens.font.footnote
    }
    QQC2.Label {
        Layout.fillWidth: true
        Layout.leftMargin: Tokens.spacing.m
        Layout.rightMargin: Tokens.spacing.m
        Layout.bottomMargin: Tokens.spacing.xs
        visible: menu.adding && menu.failedName.length > 0
        text: i18nc("@info:status %1 is a device name", "Could not connect to %1. Check that it is on and in pairing mode, then choose it again.", menu.failedName)
        wrapMode: Text.Wrap
        color: Tokens.color.destructiveText
        font.family: Tokens.font.family
        font.pixelSize: Tokens.font.footnote
    }
    MenuSeparator {
        visible: menu.adding
    }
    MenuRow {
        Layout.fillWidth: true
        visible: menu.adding
        text: i18nc("@action:inmenu", "Done")
        onClicked: menu.stopAdding()
    }
}
