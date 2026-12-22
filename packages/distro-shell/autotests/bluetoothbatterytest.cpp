/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "bluetoothbattery.h"

#include <QTest>

// The rules of Bluetooth battery levels (item 23): the address in a BlueZ
// object path, which reporting paths are coarse, and the rounding down.
// The D-Bus side needs a real device and is checked in a VM.
class BluetoothBatteryTest : public QObject
{
    Q_OBJECT

private Q_SLOTS:
    void addressFromDevicePath()
    {
        QCOMPARE(BluetoothBattery::addressForDevicePath(QStringLiteral("/org/bluez/hci0/dev_A4_C1_38_12_34_56")),
                 QStringLiteral("A4:C1:38:12:34:56"));
        // A battery object lives behind the device path.
        QCOMPARE(BluetoothBattery::addressForDevicePath(QStringLiteral("/org/bluez/hci0/dev_A4_C1_38_12_34_56/battery_1")),
                 QStringLiteral("A4:C1:38:12:34:56"));
        QCOMPARE(BluetoothBattery::addressForDevicePath(QStringLiteral("/org/bluez/hci0")), QString());
        QCOMPARE(BluetoothBattery::addressForDevicePath(QString()), QString());
    }

    void coarseSources()
    {
        // Phones over the standard service and headsets over hands-free.
        QVERIFY(BluetoothBattery::coarseSource(QStringLiteral("GATT")));
        QVERIFY(BluetoothBattery::coarseSource(QStringLiteral("HFP 1.7")));
        QVERIFY(BluetoothBattery::coarseSource(QStringLiteral("0000180f-0000-1000-8000-00805f9b34fb")));
        // Input devices and unknown paths keep the exact level.
        QVERIFY(!BluetoothBattery::coarseSource(QStringLiteral("HID")));
        QVERIFY(!BluetoothBattery::coarseSource(QString()));
    }

    void levelsRoundDown()
    {
        QCOMPARE(BluetoothBattery::roundedPercent(78), 70);
        QCOMPARE(BluetoothBattery::roundedPercent(80), 80);
        QCOMPARE(BluetoothBattery::roundedPercent(9), 0);
        QCOMPARE(BluetoothBattery::roundedPercent(100), 100);
        // A negative reading from a device is never shown as negative.
        QCOMPARE(BluetoothBattery::roundedPercent(-5), 0);
    }
};

QTEST_GUILESS_MAIN(BluetoothBatteryTest)

#include "bluetoothbatterytest.moc"
