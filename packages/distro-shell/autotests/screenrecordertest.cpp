/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "screenrecorder.h"

#include <QFile>
#include <QTemporaryDir>
#include <QTest>

using namespace Qt::StringLiterals;

// The screen recording of the capture bar: the name of the file and what is
// asked of Spectacle and ffmpeg. Nothing is recorded.
class ScreenRecorderTest : public QObject
{
    Q_OBJECT

private Q_SLOTS:
    void namesAsSpectacle()
    {
        QTemporaryDir directory;
        const QDateTime when(QDate(2026, 11, 5), QTime(9, 8, 7));
        const QString first = ScreenRecorder::recordingPath(directory.path(), when);
        QCOMPARE(first, directory.filePath(u"Screencast_20261105_090807.webm"_s));
        QFile file(first);
        QVERIFY(file.open(QIODevice::WriteOnly));
        file.close();
        QCOMPARE(ScreenRecorder::recordingPath(directory.path(), when), directory.filePath(u"Screencast_20261105_090807-1.webm"_s));
    }

    void video()
    {
        const QStringList arguments = ScreenRecorder::videoArguments(u"area"_s, u"/tmp/a b.webm"_s);
        QVERIFY(arguments.contains(u"--new-instance"_s));
        QVERIFY(arguments.contains(u"--background"_s));
        QCOMPARE(arguments.at(arguments.indexOf(u"--record"_s) + 1), u"region"_s);
        QCOMPARE(arguments.at(arguments.indexOf(u"--output"_s) + 1), u"/tmp/a b.webm"_s);
        QVERIFY(ScreenRecorder::videoArguments(u"window"_s, u"x.webm"_s).contains(u"window"_s));
        QVERIFY(ScreenRecorder::videoArguments(u"screen"_s, u"x.webm"_s).contains(u"screen"_s));
        QVERIFY(ScreenRecorder::videoArguments(u"other"_s, u"x.webm"_s).isEmpty());
    }

    // Sound is asked for only from what was switched on.
    void sound()
    {
        QVERIFY(ScreenRecorder::soundArguments(false, QString(), u"s.mka"_s).isEmpty());

        const QStringList system = ScreenRecorder::soundArguments(true, QString(), u"s.mka"_s);
        QCOMPARE(system.count(u"-i"_s), 1);
        QVERIFY(system.contains(u"@DEFAULT_MONITOR@"_s));
        QVERIFY(!system.contains(ScreenRecorder::microphoneClientName()));

        const QStringList microphone = ScreenRecorder::soundArguments(false, u"a-microphone"_s, u"s.mka"_s);
        QCOMPARE(microphone.count(u"-i"_s), 1);
        QVERIFY(microphone.contains(u"a-microphone"_s));
        QVERIFY(!microphone.contains(u"@DEFAULT_MONITOR@"_s));
        QVERIFY(!microphone.contains(ScreenRecorder::systemSoundClientName()));

        const QStringList both = ScreenRecorder::soundArguments(true, u"a-microphone"_s, u"s.mka"_s);
        QCOMPARE(both.count(u"-i"_s), 2);
        QVERIFY(both.contains(u"-filter_complex"_s));
    }

    void combined()
    {
        const QStringList arguments = ScreenRecorder::combineArguments(u"v.webm"_s, u"s.mka"_s, 250, u"o.part"_s);
        QCOMPARE(arguments.at(arguments.indexOf(u"-itsoffset"_s) + 1), u"0.250"_s);
        QCOMPARE(arguments.at(arguments.indexOf(u"-c"_s) + 1), u"copy"_s);
        QVERIFY(!arguments.contains(u"-shortest"_s));
        QCOMPARE(arguments.last(), u"o.part"_s);
        // A delay not measured, or measured wrong.
        const QStringList unknown = ScreenRecorder::combineArguments(u"v.webm"_s, u"s.mka"_s, -1, u"o.part"_s);
        QCOMPARE(unknown.at(unknown.indexOf(u"-itsoffset"_s) + 1), u"0.000"_s);
    }
};

QTEST_GUILESS_MAIN(ScreenRecorderTest)

#include "screenrecordertest.moc"
