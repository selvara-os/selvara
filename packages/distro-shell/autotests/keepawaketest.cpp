/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "keepawake.h"

#include <QDBusConnectionInterface>
#include <QDBusContext>
#include <QDateTime>
#include <QFile>
#include <QTemporaryDir>
#include <QTest>

#include <memory>

using namespace Qt::StringLiterals;

// PowerDevil's PolicyAgent, as much of it as Keep awake asks for.
class FakePolicyAgent : public QObject, protected QDBusContext
{
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "org.kde.Solid.PowerManagement.PolicyAgent")
public:
    QMap<uint, uint> held;
    uint next = 0;
    bool refuse = false;
public Q_SLOTS:
    uint AddInhibition(uint types, const QString &, const QString &)
    {
        if (refuse) {
            sendErrorReply(QDBusError::Failed, u"no"_s);
            return 0;
        }
        held.insert(++next, types);
        return next;
    }
    void ReleaseInhibition(uint cookie)
    {
        held.remove(cookie);
    }
};

// Run under dbus-run-session: the shell and the agent on two connections.
class KeepAwakeTest : public QObject
{
    Q_OBJECT
    FakePolicyAgent m_agent;
    std::unique_ptr<QTemporaryDir> m_dir;
    qint64 m_now = 0;
    QStringList m_notes;
    const QString m_service = u"org.kde.Solid.PowerManagement.PolicyAgent"_s;

    KeepAwake::Options options(const QString &session = u"1"_s)
    {
        return {[this] { return m_now; },
                [this](const QString &title, const QString &) { m_notes << title; },
                m_dir->filePath(u"run/state.json"_s),
                m_dir->filePath(u"prefs.conf"_s),
                session};
    }
    std::unique_ptr<KeepAwake> make(const QString &session = u"1"_s)
    {
        return std::make_unique<KeepAwake>(nullptr, QDBusConnection::sessionBus(), options(session));
    }

private Q_SLOTS:
    void initTestCase()
    {
        auto agent = QDBusConnection::connectToBus(QDBusConnection::SessionBus, u"agent"_s);
        if (!agent.isConnected()) {
            QSKIP("no session bus");
        }
        QVERIFY(agent.registerObject(u"/org/kde/Solid/PowerManagement/PolicyAgent"_s, &m_agent, QDBusConnection::ExportAllSlots));
        if (!agent.registerService(m_service)) {
            QSKIP("the power service of a real session is here; run on a private bus");
        }
    }
    void init()
    {
        m_dir = std::make_unique<QTemporaryDir>();
        m_now = QDateTime(QDate(2026, 12, 3), QTime(18, 0)).toMSecsSinceEpoch();
        m_notes.clear();
        m_agent.held.clear();
        m_agent.refuse = false;
    }
    void durations()
    {
        QCOMPARE(KeepAwake::durationText(1), u"1 min"_s);
        QCOMPARE(KeepAwake::durationText(15 * 60), u"15 min"_s);
        QCOMPARE(KeepAwake::durationText(3600), u"1 h"_s);
        QCOMPARE(KeepAwake::durationText(3600 + 61), u"1 h 2 min"_s);
    }
    void untilTurnedOff()
    {
        auto awake = make();
        awake->setActive(true);
        QTRY_COMPARE(m_agent.held.values(), QList<uint>{KeepAwake::changeScreenSettings});
        QVERIFY(!awake->timed());
        awake->addTime(60);
        QVERIFY(!awake->timed());
        awake->setActive(false);
        QTRY_VERIFY(m_agent.held.isEmpty());
        QVERIFY(!QFile::exists(m_dir->filePath(u"run/state.json"_s)));
        QVERIFY(m_notes.isEmpty());
    }
    void timedEnds()
    {
        auto awake = make();
        awake->startFor(900);
        QTRY_COMPARE(m_agent.held.size(), 1);
        QCOMPARE(awake->remaining(), 900);
        awake->addTime(30 * 60);
        QCOMPARE(awake->remaining(), 2700);
        QCOMPARE(awake->total(), 2700);
        m_now += 2699 * 1000;
        awake->update();
        QCOMPARE(awake->remaining(), 1);
        m_now += 5000;
        awake->update();
        QVERIFY(!awake->active());
        QTRY_VERIFY(m_agent.held.isEmpty());
        QCOMPARE(m_notes, QStringList{u"Keep Awake has ended"_s});
    }
    void untilATime()
    {
        auto awake = make();
        QVERIFY(!awake->isTomorrow(19, 30));
        QVERIFY(awake->isTomorrow(7, 0));
        QVERIFY(awake->isTomorrow(18, 0));
        awake->startUntil(19, 30);
        QCOMPARE(awake->remaining(), 90 * 60);
        QTRY_COMPARE(m_agent.held.size(), 1);
        awake->startUntil(17, 0);
        QCOMPARE(awake->remaining(), 23 * 3600);
        awake->stop();
        QTRY_VERIFY(m_agent.held.isEmpty());
    }
    void screenChoiceSwapsTheHold()
    {
        auto awake = make();
        awake->startFor(3600);
        QTRY_COMPARE(m_agent.held.values(), QList<uint>{KeepAwake::changeScreenSettings});
        awake->setKeepScreenOn(false);
        QTRY_COMPARE(m_agent.held.values(), QList<uint>{KeepAwake::interruptSession});
        awake->stop();
        QTRY_VERIFY(m_agent.held.isEmpty());
        QVERIFY(!make()->keepScreenOn());
    }
    void quickChangesLeaveNothing()
    {
        auto awake = make();
        awake->setActive(true);
        awake->setKeepScreenOn(false);
        awake->setActive(false);
        QTest::qWait(300);
        QVERIFY(m_agent.held.isEmpty());
        QCOMPARE(awake->cookie(), 0u);
    }
    void lowBatteryTurnsItOff()
    {
        auto awake = make();
        awake->setBattery(true, 40);
        awake->setActive(true);
        QTRY_COMPARE(m_agent.held.size(), 1);
        awake->setBattery(false, 10);
        QVERIFY(awake->active());
        awake->setBattery(true, KeepAwake::lowBattery);
        QVERIFY(!awake->active());
        QTRY_VERIFY(m_agent.held.isEmpty());
        awake->startFor(900);
        QVERIFY(!awake->active());
        QCOMPARE(m_notes.size(), 2);
    }
    void survivesARestart()
    {
        auto first = make();
        first->startFor(3600);
        QTRY_COMPARE(m_agent.held.size(), 1);
        first.reset();
        QTRY_VERIFY(m_agent.held.isEmpty());
        m_now += 600 * 1000;
        auto second = make();
        QVERIFY(second->timed());
        QCOMPARE(second->remaining(), 3000);
        QCOMPARE(second->total(), 3600);
        QTRY_COMPARE(m_agent.held.size(), 1);
        second.reset();
        m_now += 4000 * 1000;
        auto third = make();
        QVERIFY(!third->active());
        QCOMPARE(m_notes, QStringList{u"Keep Awake has ended"_s});
        QTest::qWait(100);
        QVERIFY(m_agent.held.isEmpty());
    }
    void anotherSessionStartsOff()
    {
        make()->setActive(true);
        QVERIFY(!make(u"2"_s)->active());
    }
    void refused()
    {
        m_agent.refuse = true;
        auto awake = make();
        awake->setActive(true);
        QTRY_VERIFY(awake->failed());
        QVERIFY(!awake->active());
        QCOMPARE(awake->cookie(), 0u);
    }
};

QTEST_GUILESS_MAIN(KeepAwakeTest)

#include "keepawaketest.moc"
