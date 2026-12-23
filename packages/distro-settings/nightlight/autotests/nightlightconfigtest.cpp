// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "nightlightconfig.h"

#include <KConfigGroup>

#include <QTemporaryDir>
#include <QTest>

using namespace Qt::StringLiterals;
using namespace NightLightConfig;

class NightLightConfigTest : public QObject
{
    Q_OBJECT

private Q_SLOTS:
    void readsAndWrites()
    {
        QTemporaryDir dir;
        auto config = KSharedConfig::openConfig(dir.filePath(u"kwinrc"_s), KConfig::SimpleConfig);
        QVERIFY(!read(config).active);
        QCOMPARE(read(config).schedule, Schedule::Sun);
        setActive(config, true);
        setSchedule(config, Schedule::Hours);
        setTemperature(config, temperatureForWarmth(100));
        QVERIFY(setHours(config, QTime(21, 30), QTime(7, 15)));
        config->reparseConfiguration();
        const State state = read(config);
        QVERIFY(state.active);
        QCOMPARE(state.schedule, Schedule::Hours);
        QCOMPARE(state.temperature, 3000);
        QCOMPARE(state.evening, QTime(21, 30));
        QCOMPARE(state.morning, QTime(7, 15));
        // KWin's own words.
        QCOMPARE(config->group(u"NightColor"_s).readEntry("Mode"), u"Times"_s);
        QCOMPARE(config->group(u"NightColor"_s).readEntry("EveningBeginFixed"), u"2130"_s);
        QVERIFY(!setHours(config, QTime(6, 0), QTime(6, 10)));
        QVERIFY(!setHours(config, QTime(23, 50), QTime(0, 10)));
        setSchedule(config, Schedule::Always);
        QCOMPARE(config->group(u"NightColor"_s).readEntry("Mode"), u"Constant"_s);
    }

    void places()
    {
        QTemporaryDir dir;
        auto config = KSharedConfig::openConfig(dir.filePath(u"kwinrc"_s), KConfig::SimpleConfig);
        setZonePlace(config, 41.9, 12.4833333);
        QVERIFY(!read(config).ownPlace);
        QCOMPARE(read(config).longitude, 12.48);
        QVERIFY(setOwnPlace(config, 41.9, 12.48));
        QVERIFY(read(config).ownPlace);
        QVERIFY(!setOwnPlace(config, 91, 0));
        reset(config);
        config->reparseConfiguration();
        QVERIFY(!read(config).ownPlace);
        QVERIFY(!config->group(u"NightColor"_s).hasKey("LatitudeFixed"));
    }

    void warmth()
    {
        QCOMPARE(temperatureForWarmth(0), 6500);
        QCOMPARE(warmthForTemperature(temperatureForWarmth(57)), 57);
    }
};

QTEST_GUILESS_MAIN(NightLightConfigTest)

#include "nightlightconfigtest.moc"
