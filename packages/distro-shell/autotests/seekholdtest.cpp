/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "seekhold.h"

#include <QtTest>

class SeekHoldTest : public QObject
{
    Q_OBJECT

private Q_SLOTS:
    void theOldPlaceIsNotBelievedAtOnce()
    {
        QVERIFY(SeekHold::isStale(10.0, 90.0, 100));
        QVERIFY(SeekHold::isStale(150.0, 90.0, 100));
        QVERIFY(!SeekHold::isStale(90.2, 90.0, 100));
        QVERIFY(!SeekHold::isStale(91.5, 90.0, 900));
    }

    void laterThePlayerIsRight()
    {
        QVERIFY(!SeekHold::isStale(10.0, 90.0, SeekHold::window));
        QVERIFY(!SeekHold::isStale(10.0, 90.0, -1));
    }
};

QTEST_APPLESS_MAIN(SeekHoldTest)
#include "seekholdtest.moc"
