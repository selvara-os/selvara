/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "capturewatcher.h"

#include <QCoreApplication>
#include <QDBusConnection>
#include <QTest>

using namespace Qt::StringLiterals;

namespace
{
const QString watcherService = u"org.kde.StatusNotifierWatcher"_s;
const QString watcherPath = u"/StatusNotifierWatcher"_s;
const QString itemPath = u"/StatusNotifierItem"_s;
}

// The two calls of the status item watcher the shell uses.
class FakeWatcher : public QObject
{
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "org.kde.StatusNotifierWatcher")
    Q_PROPERTY(QStringList RegisteredStatusNotifierItems READ items)

public:
    QStringList items() const
    {
        return m_items;
    }
    QStringList m_items;

Q_SIGNALS:
    void StatusNotifierItemRegistered(const QString &address);
    void StatusNotifierItemUnregistered(const QString &address);
};

class FakeItem : public QObject
{
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "org.kde.StatusNotifierItem")
    Q_PROPERTY(QString Status READ status)

public:
    QString status() const
    {
        return m_status;
    }
    QString m_status = u"Active"_s;
    int activations = 0;

public Q_SLOTS:
    void Activate(int, int)
    {
        ++activations;
    }

Q_SIGNALS:
    void NewStatus(const QString &status);
};

// The screen recording as read from the status items: Spectacle's item and
// nothing else, its start known only when it was seen, and the stop. A fake
// watcher and item on the session bus; skipped without one, and where a
// real watcher runs.
class CaptureWatcherTest : public QObject
{
    Q_OBJECT

private:
    QDBusConnection m_fake = QDBusConnection(QString());
    FakeWatcher m_watcher;
    FakeItem m_item;
    QString m_address;

private Q_SLOTS:
    void initTestCase()
    {
        m_fake = QDBusConnection::connectToBus(QDBusConnection::SessionBus, u"capture-fake"_s);
        if (!m_fake.isConnected()) {
            QSKIP("No session bus");
        }
        if (!m_fake.registerService(watcherService)) {
            QSKIP("A status item watcher is already running");
        }
        QVERIFY(m_fake.registerObject(watcherPath, &m_watcher,
                                      QDBusConnection::ExportAllProperties | QDBusConnection::ExportAllSignals));
        QVERIFY(m_fake.registerObject(itemPath, &m_item,
                                      QDBusConnection::ExportAllProperties | QDBusConnection::ExportAllSlots | QDBusConnection::ExportAllSignals));
        m_address = m_fake.baseService() + itemPath;
    }

    void cleanupTestCase()
    {
        QDBusConnection::disconnectFromBus(u"capture-fake"_s);
    }

    void anotherProgramIsNotARecording()
    {
        CaptureWatcher capture(nullptr, QDBusConnection::sessionBus(), [](uint) {
            return u"discord"_s;
        });
        Q_EMIT m_watcher.StatusNotifierItemRegistered(m_address);
        QTest::qWait(300);
        QVERIFY(!capture.recording());
        QVERIFY(capture.sharingText().isEmpty());
    }

    void recordingSeenStartingHasItsTime()
    {
        CaptureWatcher capture(nullptr, QDBusConnection::sessionBus(), [](uint) {
            return u"spectacle"_s;
        });
        QTest::qWait(100);
        Q_EMIT m_watcher.StatusNotifierItemRegistered(m_address);
        QTRY_VERIFY(capture.recording());
        QVERIFY(capture.recordingSince() > 0);

        capture.stopRecording();
        QTRY_COMPARE(m_item.activations, 1);

        Q_EMIT m_watcher.StatusNotifierItemUnregistered(m_address);
        QTRY_VERIFY(!capture.recording());
        QCOMPARE(capture.recordingSince(), qint64(0));
    }

    void recordingAlreadyRunningHasNoTime()
    {
        m_watcher.m_items = {m_address};
        CaptureWatcher capture(nullptr, QDBusConnection::sessionBus(), [](uint) {
            return u"spectacle"_s;
        });
        QTRY_VERIFY(capture.recording());
        QCOMPARE(capture.recordingSince(), qint64(0));

        // A passive item is no recording.
        m_item.m_status = u"Passive"_s;
        Q_EMIT m_item.NewStatus(m_item.m_status);
        QTRY_VERIFY(!capture.recording());
        m_item.m_status = u"Active"_s;
        m_watcher.m_items.clear();
    }

    void programOfThisProcess()
    {
        QCOMPARE(CaptureWatcher::programOfProcess(uint(QCoreApplication::applicationPid())), u"capturewatchertest"_s);
    }
};

QTEST_GUILESS_MAIN(CaptureWatcherTest)

#include "capturewatchertest.moc"
