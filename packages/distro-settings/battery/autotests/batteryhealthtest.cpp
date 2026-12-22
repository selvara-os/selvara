// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "batteryhealth.h"

#include <QTest>

using namespace Qt::StringLiterals;

// The health of the battery in plain words (ADR-0486). The test runs without
// message catalogs, so the words are the English source strings.
class BatteryHealthTest : public QObject
{
    Q_OBJECT

private Q_SLOTS:
    void percentFrom_data()
    {
        QTest::addColumn<double>("capacity");
        QTest::addColumn<double>("full");
        QTest::addColumn<double>("design");
        QTest::addColumn<int>("percent");
        QTest::newRow("UPower's own number") << 82.0 << 0.0 << 0.0 << 82;
        QTest::newRow("UPower's number wins over the energies") << 82.0 << 10.0 << 100.0 << 82;
        QTest::newRow("rounds") << 81.6 << 0.0 << 0.0 << 82;
        QTest::newRow("a new battery says more than 100") << 104.0 << 0.0 << 0.0 << 100;
        QTest::newRow("from the energies") << 0.0 << 41.0 << 50.0 << 82;
        QTest::newRow("the energies of a new battery") << 0.0 << 52.0 << 50.0 << 100;
        QTest::newRow("nothing known") << 0.0 << 0.0 << 0.0 << -1;
        QTest::newRow("no design energy") << 0.0 << 41.0 << 0.0 << -1;
        QTest::newRow("a battery near zero is not hidden") << 0.2 << 0.0 << 0.0 << 1;
    }

    void percentFrom()
    {
        QFETCH(double, capacity);
        QFETCH(double, full);
        QFETCH(double, design);
        QFETCH(int, percent);
        QCOMPARE(BatteryHealth::percentFrom(capacity, full, design), percent);
    }

    void rating_data()
    {
        QTest::addColumn<int>("percent");
        QTest::addColumn<QString>("key");
        QTest::newRow("100") << 100 << u"excellent"_s;
        QTest::newRow("90") << 90 << u"excellent"_s;
        QTest::newRow("89") << 89 << u"good"_s;
        QTest::newRow("80") << 80 << u"good"_s;
        QTest::newRow("79") << 79 << u"fair"_s;
        QTest::newRow("70") << 70 << u"fair"_s;
        QTest::newRow("69") << 69 << u"weak"_s;
        QTest::newRow("1") << 1 << u"weak"_s;
    }

    void rating()
    {
        QFETCH(int, percent);
        QFETCH(QString, key);
        QCOMPARE(BatteryHealth::ratingKey(BatteryHealth::ratingFor(percent)), key);
    }

    void wording()
    {
        QCOMPARE(BatteryHealth::summaryText(82), u"Your battery holds 82% of its original charge"_s);
        QCOMPARE(BatteryHealth::summaryText(100), u"Your battery holds 100% of its original charge"_s);
        QCOMPARE(BatteryHealth::ratingTitleText(BatteryHealth::Rating::Good), u"Good"_s);
        QCOMPARE(BatteryHealth::ratingTitleText(BatteryHealth::Rating::Weak), u"Weak"_s);
        QCOMPARE(BatteryHealth::ratingNoteText(BatteryHealth::Rating::Excellent), u"It lasts about as long as when it was new."_s);
        QVERIFY(BatteryHealth::ratingNoteText(BatteryHealth::Rating::Weak).contains(u"replacing"_s));
    }

    void cycles()
    {
        QCOMPARE(BatteryHealth::cyclesText(-1), QString());
        QCOMPARE(BatteryHealth::cyclesText(0), QString());
        QCOMPARE(BatteryHealth::cyclesText(1), u"It has been through about 1 full charge."_s);
        QCOMPARE(BatteryHealth::cyclesText(213), u"It has been through about 213 full charges."_s);
    }

    void nothingBeforeTheFirstAnswer()
    {
        BatteryHealth health;
        QVERIFY(!health.available());
        QCOMPARE(health.summary(), QString());
        QCOMPARE(health.rating(), QString());
    }
};

QTEST_GUILESS_MAIN(BatteryHealthTest)

#include "batteryhealthtest.moc"
