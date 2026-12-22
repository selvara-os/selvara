/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick

import org.kde.bluezqt as BluezQt
import org.kde.notificationmanager as NotificationManager

import org.@DISTRO_ID@.design

import ShellPrivate

// The system switches that change without an on-screen display of their own
// (Nightly 4, item 51): Do Not Disturb, Wi-Fi, Bluetooth, airplane mode and
// the light or dark theme. A change is announced once through
// IslandService, so the pill, or the Activity Island, shows it for a
// moment like the volume. Changes that happen together (airplane mode also
// switches Wi-Fi and Bluetooth) announce only the widest one. Volume,
// brightness and the keyboard layout come from Plasma's services already.
// Two more are announced for the taskbar's pill alone: a Bluetooth device
// that connects and charging that starts.
QtObject {
    id: events

    // Nothing is announced while the session settles after the start.
    property bool ready: false
    property Timer settle: Timer {
        interval: 8000
        running: true
        onTriggered: {
            events.wifi = NetworkStatus.wirelessEnabled;
            events.bluetooth = BluezQt.Manager.bluetoothOperational;
            events.airplane = events.airplaneNow;
            events.dark = Tokens.dark;
            events.quiet = events.quietNow;
            events.connectedAddresses = events.addressesNow();
            events.chargingArmed = !BatteryStatus.charging && !BatteryStatus.pluggedIn;
            events.ready = true;
        }
    }

    property bool wifi: false
    property bool bluetooth: false
    property bool airplane: false
    property bool dark: false
    property bool quiet: false

    property NotificationManager.Settings notificationSettings: NotificationManager.Settings {
        live: true
    }
    readonly property bool quietNow: {
        const until = notificationSettings.notificationsInhibitedUntil;
        return (until !== undefined && !isNaN(until.getTime()) && until > DndSchedule.now) || notificationSettings.notificationsInhibitedByApplication;
    }
    readonly property bool airplaneNow: NetworkStatus.wirelessAvailable && !NetworkStatus.wirelessEnabled && !NetworkStatus.wwanEnabled
        && (BluezQt.Manager.usableAdapter === null || BluezQt.Manager.bluetoothBlocked)
    readonly property bool wifiNow: NetworkStatus.wirelessEnabled
    readonly property bool bluetoothNow: BluezQt.Manager.bluetoothOperational
    readonly property bool darkNow: Tokens.dark

    // The devices connected at the last look, to tell the new ones.
    property var connectedAddresses: []
    function addressesNow() {
        const addresses = [];
        const devices = BluezQt.Manager.connectedDevices;
        for (let i = 0; i < devices.length; ++i)
            addresses.push(devices[i].address);
        return addresses;
    }
    function reportDevices() {
        if (!ready)
            return;
        const addresses = addressesNow();
        const added = addresses.filter(address => connectedAddresses.indexOf(address) < 0);
        connectedAddresses = addresses;
        for (const address of added)
            IslandService.announceBluetoothDevice(address);
    }
    property Connections devices: Connections {
        target: BluezQt.Manager
        function onConnectedDevicesChanged() {
            events.reportDevices();
        }
        function onDeviceChanged() {
            events.reportDevices();
        }
    }

    // Charging that starts is announced once for each time the charger is
    // connected: a battery held at its charge limit switches between
    // charging and not while it stays plugged in.
    property bool chargingArmed: false
    function reportCharging() {
        if (!ready)
            return;
        if (!BatteryStatus.charging && !BatteryStatus.pluggedIn) {
            chargingArmed = true;
        } else if (BatteryStatus.charging && chargingArmed) {
            chargingArmed = false;
            IslandService.announceCharging();
        }
    }
    property Connections battery: Connections {
        target: BatteryStatus
        function onChanged() {
            events.reportCharging();
        }
    }

    onAirplaneNowChanged: collect.restart()
    onWifiNowChanged: collect.restart()
    onBluetoothNowChanged: collect.restart()
    onDarkNowChanged: collect.restart()
    onQuietNowChanged: collect.restart()

    // Changes that come together are looked at together; the wait also lets
    // an announcement of the system itself come first.
    property Timer collect: Timer {
        interval: 350
        onTriggered: events.report()
    }

    function report() {
        if (!ready)
            return;
        let icon = "";
        let text = "";
        if (airplaneNow !== airplane) {
            icon = "flightmode-on";
            text = airplaneNow ? i18nc("@info:status a system switch", "Airplane mode on") : i18nc("@info:status a system switch", "Airplane mode off");
        } else if (wifiNow !== wifi && NetworkStatus.wirelessAvailable) {
            icon = wifiNow ? "network-wireless-symbolic" : "network-wireless-offline-symbolic";
            text = wifiNow ? i18nc("@info:status a system switch", "Wi-Fi on") : i18nc("@info:status a system switch", "Wi-Fi off");
        } else if (bluetoothNow !== bluetooth) {
            icon = bluetoothNow ? "@DISTRO_ID@-bluetooth-symbolic" : "@DISTRO_ID@-bluetooth-off-symbolic";
            text = bluetoothNow ? i18nc("@info:status a system switch", "Bluetooth on") : i18nc("@info:status a system switch", "Bluetooth off");
        } else if (darkNow !== dark) {
            icon = darkNow ? "weather-clear-night" : "weather-clear";
            text = darkNow ? i18nc("@info:status a system switch", "Dark theme") : i18nc("@info:status a system switch", "Light theme");
        } else if (quietNow !== quiet) {
            icon = "@DISTRO_ID@-do-not-disturb-symbolic";
            text = quietNow ? i18nc("@info:status", "Do Not Disturb is on") : i18nc("@info:status a system switch", "Do Not Disturb is off");
        }
        wifi = wifiNow;
        bluetooth = bluetoothNow;
        airplane = airplaneNow;
        dark = darkNow;
        quiet = quietNow;
        if (text.length > 0)
            IslandService.announce(icon, text);
    }
}
