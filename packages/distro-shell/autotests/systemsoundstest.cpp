/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "systemsounds.h"

#include <QTest>

// Which announcements of the kernel make a sound.
class SystemSoundsTest : public QObject
{
    Q_OBJECT

private Q_SLOTS:
    void usbAction_data()
    {
        QTest::addColumn<QList<QByteArray>>("fields");
        QTest::addColumn<QByteArray>("action");

        QTest::newRow("stick in") << QList<QByteArray>{"add@/devices/pci0000:00/usb1/1-2", "ACTION=add", "SUBSYSTEM=usb", "DEVTYPE=usb_device", "TYPE=0/0/0"}
                                  << QByteArray("add");
        QTest::newRow("stick out") << QList<QByteArray>{"remove@/devices/pci0000:00/usb1/1-2", "ACTION=remove", "SUBSYSTEM=usb", "DEVTYPE=usb_device", "TYPE=0/0/0"}
                                   << QByteArray("remove");
        QTest::newRow("its interface") << QList<QByteArray>{"add@/devices/pci0000:00/usb1/1-2/1-2:1.0", "ACTION=add", "SUBSYSTEM=usb", "DEVTYPE=usb_interface"}
                                       << QByteArray();
        QTest::newRow("a hub") << QList<QByteArray>{"add@/devices/pci0000:00/usb1/1-1", "ACTION=add", "SUBSYSTEM=usb", "DEVTYPE=usb_device", "TYPE=9/0/1"}
                               << QByteArray();
        QTest::newRow("its driver") << QList<QByteArray>{"bind@/devices/pci0000:00/usb1/1-2", "ACTION=bind", "SUBSYSTEM=usb", "DEVTYPE=usb_device", "TYPE=0/0/0"}
                                    << QByteArray();
        QTest::newRow("a disk") << QList<QByteArray>{"add@/devices/virtual/block/loop0", "ACTION=add", "SUBSYSTEM=block", "DEVTYPE=disk"} << QByteArray();
        QTest::newRow("nothing") << QList<QByteArray>{} << QByteArray();
    }
    void usbAction()
    {
        QFETCH(QList<QByteArray>, fields);
        QFETCH(QByteArray, action);
        QCOMPARE(SystemSounds::usbAction(fields.join('\0')), action);
    }
};

QTEST_GUILESS_MAIN(SystemSoundsTest)
#include "systemsoundstest.moc"
