// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include <QTest>

#include "safegraphics.h"

class SafeGraphicsTest : public QObject
{
    Q_OBJECT
private Q_SLOTS:
    void commandLine_data()
    {
        QTest::addColumn<QByteArray>("line");
        QTest::addColumn<bool>("safe");
        QTest::newRow("normal") << QByteArray("BOOT_IMAGE=/vmlinuz root=UUID=x ro quiet splash\n") << false;
        QTest::newRow("safe graphics") << QByteArray("BOOT_IMAGE=/vmlinuz root=UUID=x ro nomodeset vga=normal\n") << true;
        QTest::newRow("recovery") << QByteArray("root=UUID=x ro systemd.unit=selvara-recovery.target nomodeset\n") << true;
        QTest::newRow("only a part of a word") << QByteArray("root=UUID=x ro mynomodeset=1 nomodeset2\n") << false;
        QTest::newRow("empty") << QByteArray() << false;
    }
    void commandLine()
    {
        QFETCH(QByteArray, line);
        QFETCH(bool, safe);
        QCOMPARE(SafeGraphics::inCommandLine(line), safe);
    }
};

QTEST_GUILESS_MAIN(SafeGraphicsTest)
#include "safegraphicstest.moc"
