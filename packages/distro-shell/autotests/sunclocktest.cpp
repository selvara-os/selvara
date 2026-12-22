/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "sunclock.h"

#include <QTest>

// Sunrise and sunset worked out on the computer, for the day and night
// wallpaper.
class SunClockTest : public QObject
{
    Q_OBJECT

private Q_SLOTS:
    void rome()
    {
        // Rome on 14 November 2026: sunrise about 06:58 and sunset about
        // 16:51 local time (UTC+1), as almanacs give it.
        const auto t = SunClock::times(QDate(2026, 11, 14), 41.9, 12.483);
        QVERIFY(!t.alwaysUp && !t.alwaysDown);
        QCOMPARE(t.sunrise.date(), QDate(2026, 11, 14));
        QVERIFY(qAbs(t.sunrise.secsTo(QDateTime(QDate(2026, 11, 14), QTime(5, 58), QTimeZone::UTC))) < 4 * 60);
        QVERIFY(qAbs(t.sunset.secsTo(QDateTime(QDate(2026, 11, 14), QTime(15, 51), QTimeZone::UTC))) < 4 * 60);
    }

    void polarNight()
    {
        // Tromsø in December: the sun does not rise.
        QVERIFY(SunClock::times(QDate(2026, 12, 21), 69.65, 18.96).alwaysDown);
        // And in June it does not set.
        QVERIFY(SunClock::times(QDate(2026, 6, 21), 69.65, 18.96).alwaysUp);
    }

    void zone()
    {
        double latitude = 0;
        double longitude = 0;
        QVERIFY(SunClock::zoneCoordinates("Europe/Rome", &latitude, &longitude));
        QVERIFY(qAbs(latitude - 41.9) < 0.1);
        QVERIFY(qAbs(longitude - 12.48) < 0.1);
        QVERIFY(SunClock::zoneCoordinates("America/Los_Angeles", &latitude, &longitude));
        QVERIFY(longitude < -118 && longitude > -119);
        QVERIFY(!SunClock::zoneCoordinates("Nowhere/Nothing", &latitude, &longitude));
    }
};

QTEST_GUILESS_MAIN(SunClockTest)

#include "sunclocktest.moc"
