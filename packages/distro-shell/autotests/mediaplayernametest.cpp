/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "mediaplayer.h"

#include <KService>

#include <QDir>
#include <QFile>
#include <QStandardPaths>
#include <QTest>

using namespace Qt::StringLiterals;

// The name shown for a media player: the one of its desktop entry, or none.
// What the player calls itself over MPRIS ("@vendor/client") never shows.
class MediaPlayerNameTest : public QObject
{
    Q_OBJECT

private:
    void writeEntry(const QString &id, const QString &name)
    {
        const QString folder = QStandardPaths::writableLocation(QStandardPaths::ApplicationsLocation);
        QVERIFY(QDir().mkpath(folder));
        QFile file(folder + u'/' + id + u".desktop"_s);
        QVERIFY(file.open(QIODevice::WriteOnly));
        file.write("[Desktop Entry]\nType=Application\nExec=true\nName=" + name.toUtf8() + '\n');
    }

private Q_SLOTS:
    void initTestCase()
    {
        QStandardPaths::setTestModeEnabled(true);
        writeEntry(u"org.example.player"_s, u"Example Player"_s);
        writeEntry(u"org.example.internal"_s, u"@vendor/client"_s);
    }

    void nameFromTheDesktopEntry()
    {
        if (!KService::serviceByDesktopName(u"org.example.player"_s)) {
            QSKIP("The service cache does not list the test's own entries here");
        }
        QCOMPARE(MediaPlayer::nameForDesktopEntry(u"org.example.player"_s), u"Example Player"_s);
    }

    void nothingWithoutAnInstalledEntry()
    {
        QCOMPARE(MediaPlayer::nameForDesktopEntry(QString()), QString());
        QCOMPARE(MediaPlayer::nameForDesktopEntry(u"@vendor/client"_s), QString());
        QCOMPARE(MediaPlayer::nameForDesktopEntry(u"org.example.missing"_s), QString());
    }

    void aPackageNameIsNoName()
    {
        if (!KService::serviceByDesktopName(u"org.example.internal"_s)) {
            QSKIP("The service cache does not list the test's own entries here");
        }
        QCOMPARE(MediaPlayer::nameForDesktopEntry(u"org.example.internal"_s), QString());
    }
};

QTEST_GUILESS_MAIN(MediaPlayerNameTest)

#include "mediaplayernametest.moc"
