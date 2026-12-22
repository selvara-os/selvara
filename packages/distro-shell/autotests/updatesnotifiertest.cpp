/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "updatesnotifier.h"
#include "updatesstatus.h"

#include <QRegularExpression>

#include <QTest>

using namespace Qt::StringLiterals;

class UpdatesNotifierTest : public QObject
{
    Q_OBJECT

private Q_SLOTS:
    void night()
    {
        QVERIFY(!UpdatesNotifier::isNight(1));
        QVERIFY(UpdatesNotifier::isNight(2));
        QVERIFY(UpdatesNotifier::isNight(4));
        QVERIFY(!UpdatesNotifier::isNight(5));
        QVERIFY(!UpdatesNotifier::isNight(14));
    }

    void titles()
    {
        QCOMPARE(UpdatesStatus::titleFor(u"release"_s, u"Canopy Beta 1 Nightly 3"_s), u"Nightly 3 available"_s);
        QCOMPARE(UpdatesStatus::titleFor(u"release"_s, QString()), u"@DISTRO_NAME@ Update available"_s);
        QCOMPARE(UpdatesStatus::titleFor(u"security"_s, QString()), u"Security Update available"_s);
        // Never a number of packages.
        QVERIFY(!UpdatesStatus::titleFor(u"security"_s, QString()).contains(QRegularExpression(u"\\d"_s)));
    }

    void status()
    {
        const auto status = UpdatesStatus::parseStatus(u"system=3\napps=4\nkind=security\nlabel=\nsignature=ab12\n"_s);
        QCOMPARE(status.value(u"system"_s), u"3"_s);
        QCOMPARE(status.value(u"apps"_s), u"4"_s);
        QCOMPARE(status.value(u"kind"_s), u"security"_s);
        QVERIFY(status.value(u"label"_s).isEmpty());
        QCOMPARE(status.value(u"signature"_s), u"ab12"_s);
    }

    void results()
    {
        const QStringList installed = UpdatesNotifier::resultTexts(u"installed"_s, u"@DISTRO_NAME@"_s, u"Canopy Beta 1"_s);
        QCOMPARE(installed.size(), 2);
        QCOMPARE(installed.at(0), u"@DISTRO_NAME@ was updated to Canopy Beta 1"_s);
        QVERIFY(installed.at(1).isEmpty());

        const QStringList rolledBack = UpdatesNotifier::resultTexts(u"rolled-back"_s, u"@DISTRO_NAME@"_s, u"1"_s);
        QCOMPARE(rolledBack.at(0), u"The update couldn't be installed"_s);
        QCOMPARE(rolledBack.at(1), u"Your computer wasn't changed. It will try again later."_s);
        // A missing Ring is named, and the advice is to free disk space.
        const QStringList noRing = UpdatesNotifier::resultTexts(u"no-ring"_s, u"@DISTRO_NAME@"_s, u"1"_s);
        QCOMPARE(noRing.at(0), rolledBack.at(0));
        QCOMPARE(noRing.at(1), u"A Ring could not be made first, so nothing was changed. Free some disk space; it will try again later."_s);

        const QStringList failed = UpdatesNotifier::resultTexts(u"failed"_s, u"@DISTRO_NAME@"_s, u"1"_s);
        QCOMPARE(failed.at(1), u"It will try again later."_s);
        QCOMPARE(UpdatesNotifier::resultTexts(u"failed"_s, u"@DISTRO_NAME@"_s, u"1"_s, u"Not enough space."_s).at(1), u"Not enough space."_s);

        QVERIFY(UpdatesNotifier::resultTexts(u"something"_s, u"@DISTRO_NAME@"_s, u"1"_s).isEmpty());
    }
};

QTEST_GUILESS_MAIN(UpdatesNotifierTest)

#include "updatesnotifiertest.moc"
