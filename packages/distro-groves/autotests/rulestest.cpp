/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "rules.h"

#include <QTest>

// Which fact keeps an app of an inactive Grove awake, and in which order.
class RulesTest : public QObject
{
    Q_OBJECT

private Q_SLOTS:
    void nothingSleeps()
    {
        QCOMPARE(Rules::reason({}), Rules::Reason::None);
    }

    void each()
    {
        Activity a;
        a.disk = true;
        QCOMPARE(Rules::reason(a), Rules::Reason::Disk);
        a.network = true;
        QCOMPARE(Rules::reason(a), Rules::Reason::Network);
        a.playingAudio = true;
        QCOMPARE(Rules::reason(a), Rules::Reason::Audio);
        a.capturing = true;
        QCOMPARE(Rules::reason(a), Rules::Reason::Call);
        a.keepRunning = true;
        QCOMPARE(Rules::reason(a), Rules::Reason::KeepRunning);
    }

    void names()
    {
        QCOMPARE(Rules::name(Rules::Reason::Call), QStringLiteral("call"));
        QCOMPARE(Rules::name(Rules::Reason::KeepRunning), QStringLiteral("keep-running"));
    }

    void downloadRate()
    {
        // 256 KiB/s is the line.
        QVERIFY(!Rules::isDownloadRate(128 * 1024, 500));
        QVERIFY(Rules::isDownloadRate(128 * 1024 + 1, 500));
        QVERIFY(Rules::isDownloadRate(10 * 1024 * 1024, 5000));
        // A session file written every few seconds is not a download.
        QVERIFY(!Rules::isDownloadRate(200 * 1024, 5000));
        QVERIFY(!Rules::isDownloadRate(1024 * 1024, 0));
    }
};

QTEST_GUILESS_MAIN(RulesTest)
#include "rulestest.moc"
