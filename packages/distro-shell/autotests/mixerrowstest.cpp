/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "mixerrows.h"

#include <QTest>

using namespace Qt::StringLiterals;

// Which applications the app volume page lists, and when (ADR-0935).
class MixerRowsTest : public QObject
{
    Q_OBJECT

    static MixerRows::App app(const QString &id, bool playing = true)
    {
        return {id, id.toUpper(), playing};
    }

private Q_SLOTS:
    void anApplicationThatPlaysIsListedAtOnce()
    {
        MixerRows rows;
        QVERIFY(rows.update(0, {app(u"a"_s)}));
        QCOMPARE(rows.rows().size(), 1);
        QVERIFY(!rows.rows().first().leaving);
    }

    void aShortSoundNeverMakesARow()
    {
        MixerRows rows;
        // A stream of a notification: controllable for a second and a half,
        // not yet playing (AppAudio::playing waits 2 s), then gone.
        QVERIFY(!rows.update(0, {app(u"chat"_s, false)}));
        QVERIFY(!rows.update(800, {app(u"chat"_s, false)}));
        QVERIFY(!rows.update(1500, {app(u"chat"_s, false)}));
        QVERIFY(!rows.update(1600, {}));
        QVERIFY(rows.rows().isEmpty());
        QCOMPARE(rows.nextChange(1600), qint64(-1));
        // Another one a little later does not add up with the first.
        QVERIFY(!rows.update(1700, {app(u"chat"_s, false)}));
        QVERIFY(!rows.update(3000, {app(u"chat"_s, false)}));
        QVERIFY(rows.rows().isEmpty());
    }

    void aPausedPlayerIsListedAfterItHasStayed()
    {
        MixerRows rows;
        QVERIFY(!rows.update(0, {app(u"player"_s, false)}));
        QCOMPARE(rows.nextChange(0), MixerRows::settleMs);
        QVERIFY(!rows.update(1999, {app(u"player"_s, false)}));
        QVERIFY(rows.update(2000, {app(u"player"_s, false)}));
        QCOMPARE(rows.rows().size(), 1);
    }

    void aRowStaysAFewSecondsAfterItsSoundHasGone()
    {
        MixerRows rows;
        rows.update(0, {app(u"a"_s)});
        // The track changes: no stream for a moment.
        QVERIFY(rows.update(1000, {}));
        QCOMPARE(rows.rows().size(), 1);
        QVERIFY(rows.rows().first().leaving);
        // It leaves lingerMs after the sound was found to have gone.
        QCOMPARE(rows.nextChange(1000), MixerRows::lingerMs);
        QCOMPARE(rows.nextChange(3000), MixerRows::lingerMs - 2000);
        // It comes back: the same row, no longer leaving.
        QVERIFY(rows.update(3000, {app(u"a"_s, false)}));
        QCOMPARE(rows.rows().size(), 1);
        QVERIFY(!rows.rows().first().leaving);
        QCOMPARE(rows.nextChange(3000), qint64(-1));
        // It goes for good, lingerMs after the sound was found to have gone
        // (no update came in between: the sound server was quiet).
        QVERIFY(rows.update(4000, {}));
        QVERIFY(!rows.update(4000 + MixerRows::lingerMs - 1, {}));
        QVERIFY(rows.update(4000 + MixerRows::lingerMs, {}));
        QVERIFY(rows.rows().isEmpty());
        QCOMPARE(rows.nextChange(20000), qint64(-1));
    }

    void rowsKeepTheOrderOfTheirNames()
    {
        MixerRows rows;
        rows.update(0, {app(u"b"_s), app(u"c"_s)});
        rows.update(10, {app(u"c"_s), app(u"a"_s), app(u"b"_s)});
        const auto list = rows.rows();
        QCOMPARE(list.size(), 3);
        QCOMPARE(list.at(0).appId, u"a"_s);
        QCOMPARE(list.at(1).appId, u"b"_s);
        QCOMPARE(list.at(2).appId, u"c"_s);
        // The same input changes nothing.
        QVERIFY(!rows.update(20, {app(u"c"_s), app(u"a"_s), app(u"b"_s)}));
    }

    void clearForgetsEverything()
    {
        MixerRows rows;
        rows.update(0, {app(u"a"_s)});
        rows.clear();
        QVERIFY(rows.rows().isEmpty());
        QCOMPARE(rows.nextChange(0), qint64(-1));
    }
};

QTEST_GUILESS_MAIN(MixerRowsTest)
#include "mixerrowstest.moc"
