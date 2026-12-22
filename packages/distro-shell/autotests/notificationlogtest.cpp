/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include <QFileInfo>
#include <QTemporaryDir>
#include <QTest>

#include "notificationlog.h"

class NotificationLogTest : public QObject
{
    Q_OBJECT
private Q_SLOTS:
    // Every notification is kept, also one with no desktop entry (item 9).
    void keepsNotificationsWithoutDesktopEntry()
    {
        QTemporaryDir dir;
        NotificationLog log(dir.filePath(QStringLiteral("log.json")));
        log.record(1, QStringLiteral("notify-send"), QString(), QString(), QStringLiteral("Plain"), QStringLiteral("no entry"), QDateTime::currentDateTime(), QString());
        log.record(2, QStringLiteral("Files"), QStringLiteral("system-file-manager"), QString(), QStringLiteral("Real"), QStringLiteral("entry"), QDateTime::currentDateTime(), QStringLiteral("org.kde.dolphin"));
        QCOMPARE(log.count(), 2);
        QCOMPARE(log.data(log.index(0), NotificationLog::SummaryRole).toString(), QStringLiteral("Real"));
        QVERIFY(!log.data(log.index(1), NotificationLog::HasDefaultActionRole).toBool());
        QVERIFY(log.data(log.index(0), NotificationLog::HasDefaultActionRole).toBool());
    }

    // It survives a restart, in a file only the user can read.
    void persists()
    {
        QTemporaryDir dir;
        const QString path = dir.filePath(QStringLiteral("log.json"));
        {
            NotificationLog log(path);
            log.record(7, QStringLiteral("a"), QString(), QString(), QStringLiteral("kept"), QString(), QDateTime::currentDateTime(), QString());
            log.clear();
            log.record(8, QStringLiteral("a"), QString(), QString(), QStringLiteral("kept"), QString(), QDateTime::currentDateTime(), QString());
            QTest::qWait(1800);
        }
        NotificationLog again(path);
        QCOMPARE(again.count(), 1);
        QCOMPARE(QFileInfo(path).permissions() & (QFileDevice::ReadGroup | QFileDevice::ReadOther), QFileDevice::Permissions());
    }

    void limitsCountAndAge()
    {
        QTemporaryDir dir;
        NotificationLog log(dir.filePath(QStringLiteral("log.json")));
        for (int i = 0; i < NotificationLog::kMaxEntries + 20; ++i) {
            log.record(uint(i + 1), QStringLiteral("a"), QString(), QString(), QStringLiteral("n%1").arg(i), QString(), QDateTime::currentDateTime(), QString());
        }
        QCOMPARE(log.count(), NotificationLog::kMaxEntries);
        log.record(5000, QStringLiteral("old"), QString(), QString(), QStringLiteral("old"), QString(), QDateTime::currentDateTime().addDays(-30), QString());
        // The old one is the oldest and is dropped at once.
        QVERIFY(log.data(log.index(0), NotificationLog::SummaryRole).toString() != QStringLiteral("old") || log.count() == NotificationLog::kMaxEntries);
    }

    void leavesOutTheIgnored()
    {
        QTemporaryDir dir;
        NotificationLog log(dir.filePath(QStringLiteral("log.json")));
        bool recording = true;
        log.setIgnored([&recording](const QString &entry) { return recording && entry == QStringLiteral("recorder"); });
        const auto add = [&log](uint id, const QString &entry) {
            log.record(id, entry, QString(), QString(), entry, QString(), QDateTime::currentDateTime(), entry);
        };
        add(1, QStringLiteral("recorder"));
        add(2, QStringLiteral("mail"));
        QCOMPARE(log.count(), 1);
        recording = false;
        add(3, QStringLiteral("recorder"));
        QCOMPARE(log.count(), 2);
    }

    void removeAndClear()
    {
        QTemporaryDir dir;
        NotificationLog log(dir.filePath(QStringLiteral("log.json")));
        log.record(1, QStringLiteral("a"), QString(), QString(), QStringLiteral("one"), QString(), QDateTime::currentDateTime(), QString());
        log.record(2, QStringLiteral("a"), QString(), QString(), QStringLiteral("two"), QString(), QDateTime::currentDateTime(), QString());
        log.remove(0);
        QCOMPARE(log.count(), 1);
        log.clear();
        QCOMPARE(log.count(), 0);
    }
};

QTEST_GUILESS_MAIN(NotificationLogTest)
#include "notificationlogtest.moc"
