/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "batteryalert.h"

#include <QTest>

class BatteryAlertTest : public QObject
{
    Q_OBJECT

private Q_SLOTS:
    void goodBatteryIsToldOnceAtTheLowLevel()
    {
        BatteryAlert alert;
        QCOMPARE(alert.step(31, true, 92, 10), BatteryAlert::None);
        QCOMPARE(alert.step(20, true, 92, 10), BatteryAlert::None);
        QCOMPARE(alert.step(10, true, 92, 10), BatteryAlert::Low);
        QCOMPARE(alert.step(9, true, 92, 10), BatteryAlert::None);
        // One point up and down again is not a new event.
        QCOMPARE(alert.step(11, true, 92, 10), BatteryAlert::None);
        QCOMPARE(alert.step(10, true, 92, 10), BatteryAlert::None);
    }
    void wornBatteryIsToldEarly()
    {
        BatteryAlert alert;
        QCOMPARE(alert.step(31, true, 28, 10), BatteryAlert::None);
        QCOMPARE(alert.step(30, true, 28, 10), BatteryAlert::Early);
        QCOMPARE(alert.step(29, true, 28, 10), BatteryAlert::None);
        QCOMPARE(alert.step(10, true, 28, 10), BatteryAlert::Low);
        // A drop straight to the low level gives one warning, not two.
        BatteryAlert drop;
        QCOMPARE(drop.step(45, true, 28, 10), BatteryAlert::None);
        QCOMPARE(drop.step(4, true, 28, 10), BatteryAlert::Low);
        QCOMPARE(drop.step(4, true, 28, 10), BatteryAlert::None);
    }
    void chargerStartsOver()
    {
        BatteryAlert alert;
        QCOMPARE(alert.step(25, true, 28, 10), BatteryAlert::Early);
        QCOMPARE(alert.step(25, false, 28, 10), BatteryAlert::None);
        QCOMPARE(alert.step(26, true, 28, 10), BatteryAlert::Early);
    }
    void unknownHealthIsNotWorn()
    {
        BatteryAlert alert;
        QCOMPARE(alert.step(20, true, 0, 10), BatteryAlert::None);
    }
};

QTEST_GUILESS_MAIN(BatteryAlertTest)
#include "batteryalerttest.moc"
