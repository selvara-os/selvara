/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick

import org.kde.bluezqt as BluezQt

import ShellPrivate

// The batteries of what is paired or plugged in: the connected Bluetooth
// devices that report theirs, as the system's Bluetooth service already
// tells the shell, and what UPower lists (a mouse on a receiver, a
// keyboard, a controller, a headset, a phone), each once (PowerDevices,
// ADR-0937). Nothing is asked for them. Every entry has "name", "kind",
// "kindName", "icon", "percent", "coarse", "charging" and "low".
QtObject {
    readonly property var list: {
        const out = [];
        const revision = BluetoothBatteries.revision;
        for (const device of BluezQt.Manager.connectedDevices) {
            if (!device || !device.battery || revision < 0)
                continue;
            const coarse = BluetoothBatteries.coarse(device.address);
            out.push({ name: device.name, address: device.address, icon: device.icon, coarse: coarse,
                percent: coarse ? BluetoothBatteries.shownPercent(device.address, device.battery.percentage) : device.battery.percentage });
        }
        // The one that runs out first, first.
        return PowerDevices.revision < 0 ? [] : PowerDevices.combine(out);
    }
}
