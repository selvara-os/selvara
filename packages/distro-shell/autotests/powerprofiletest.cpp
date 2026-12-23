/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "powerprofile.h"

#include <QDBusArgument>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusVariant>
#include <QDBusVirtualObject>
#include <QSignalSpy>
#include <QTest>

using namespace Qt::StringLiterals;

namespace
{
const QString propertiesInterface = u"org.freedesktop.DBus.Properties"_s;

// A stand-in for power-profiles-daemon, on the private bus of the test and
// nowhere else: Get, GetAll and Set of the properties the shell reads, and
// PropertiesChanged when they change.
class FakeDaemon : public QDBusVirtualObject
{
public:
    FakeDaemon(const QDBusConnection &bus, const QString &service)
        : m_bus(bus)
        , m_service(service)
    {
        QString path = u"/"_s + service;
        path.replace(u'.', u'/');
        m_path = path;
    }

    bool start()
    {
        return m_bus.registerVirtualObject(m_path, this) && m_bus.registerService(m_service);
    }

    void stop()
    {
        m_bus.unregisterService(m_service);
        m_bus.unregisterObject(m_path);
    }

    // What the daemon would do by itself: another program changed it.
    void change(const QString &active)
    {
        this->active = active;
        announce({{u"ActiveProfile"_s, active}});
    }

    void degrade(const QString &reason)
    {
        degraded = reason;
        announce({{u"PerformanceDegraded"_s, reason}});
    }

    QString introspect(const QString &) const override
    {
        return {};
    }

    bool handleMessage(const QDBusMessage &message, const QDBusConnection &connection) override
    {
        if (message.interface() != propertiesInterface) {
            return false;
        }
        const QString member = message.member();
        if (member == u"GetAll"_s) {
            connection.send(message.createReply(QVariant::fromValue(all())));
            return true;
        }
        if (member == u"Set"_s) {
            const QString name = message.arguments().value(1).toString();
            const QString value = message.arguments().value(2).value<QDBusVariant>().variant().toString();
            sets.append(name + u"="_s + value);
            if (reject) {
                connection.send(message.createErrorReply(QDBusError::AccessDenied, u"not allowed"_s));
                return true;
            }
            connection.send(message.createReply());
            change(value);
            return true;
        }
        return false;
    }

    QStringList offered{u"power-saver"_s, u"balanced"_s, u"performance"_s};
    QString active = u"balanced"_s;
    QString degraded;
    QString inhibited;
    bool reject = false;
    QStringList sets;

private:
    QVariantMap all() const
    {
        QDBusArgument profiles;
        profiles.beginArray(QMetaType::fromType<QVariantMap>());
        for (const QString &id : offered) {
            profiles << QVariantMap{{u"Profile"_s, id}, {u"Driver"_s, u"placeholder"_s}};
        }
        profiles.endArray();
        return {{u"ActiveProfile"_s, active},
                {u"Profiles"_s, QVariant::fromValue(profiles)},
                {u"PerformanceDegraded"_s, degraded},
                {u"PerformanceInhibited"_s, inhibited},
                {u"Version"_s, u"0.30"_s}};
    }

    void announce(const QVariantMap &changed)
    {
        auto signal = QDBusMessage::createSignal(m_path, propertiesInterface, u"PropertiesChanged"_s);
        signal << m_service << changed << QStringList();
        m_bus.send(signal);
    }

    QDBusConnection m_bus;
    QString m_service;
    QString m_path;
};

const QString newName = u"org.freedesktop.UPower.PowerProfiles"_s;
const QString oldName = u"net.hadess.PowerProfiles"_s;
}

// The power mode through power-profiles-daemon (ADR-0945), against a daemon
// of our own on the private bus dbus-run-session gives the test.
class PowerProfileTest : public QObject
{
    Q_OBJECT

    QDBusConnection m_daemonBus{QStringLiteral("none")};
    QDBusConnection m_clientBus{QStringLiteral("none")};

private Q_SLOTS:
    void initTestCase()
    {
        // Only a private bus: the real session's services are never touched.
        if (qEnvironmentVariableIsEmpty("POWERPROFILE_PRIVATE_BUS")) {
            QSKIP("needs dbus-run-session (POWERPROFILE_PRIVATE_BUS)");
        }
        m_daemonBus = QDBusConnection::connectToBus(QDBusConnection::SessionBus, u"fake-daemon"_s);
        m_clientBus = QDBusConnection::connectToBus(QDBusConnection::SessionBus, u"client"_s);
        QVERIFY(m_daemonBus.isConnected());
        QVERIFY(m_clientBus.isConnected());
    }

    void listsTheModesTheDaemonOffersInOrder()
    {
        FakeDaemon daemon(m_daemonBus, newName);
        daemon.offered = {u"performance"_s, u"power-saver"_s, u"balanced"_s};
        QVERIFY(daemon.start());
        PowerProfile profile(m_clientBus, {newName, oldName});
        QTRY_VERIFY(profile.available());
        QCOMPARE(profile.profile(), u"balanced"_s);
        const QVariantList list = profile.profiles();
        QCOMPARE(list.size(), 3);
        QCOMPARE(list.at(0).toMap().value(u"id"_s).toString(), u"power-saver"_s);
        QCOMPARE(list.at(0).toMap().value(u"name"_s).toString(), u"Power saver"_s);
        QCOMPARE(list.at(1).toMap().value(u"name"_s).toString(), u"Balanced"_s);
        QCOMPARE(list.at(2).toMap().value(u"name"_s).toString(), u"Performance"_s);
        for (const QVariant &entry : list) {
            QVERIFY(!entry.toMap().value(u"effect"_s).toString().isEmpty());
        }
        QCOMPARE(profile.currentIndex(), 1);
        daemon.stop();
    }

    void aChangeMadeElsewhereShowsAtOnce()
    {
        FakeDaemon daemon(m_daemonBus, newName);
        QVERIFY(daemon.start());
        PowerProfile profile(m_clientBus, {newName, oldName});
        QTRY_VERIFY(profile.available());
        QSignalSpy changed(&profile, &PowerProfile::changed);
        daemon.change(u"power-saver"_s);
        QTRY_COMPARE(profile.profile(), u"power-saver"_s);
        QCOMPARE(profile.currentIndex(), 0);
        QVERIFY(changed.count() >= 1);
        daemon.stop();
    }

    void settingGoesThroughTheDaemon()
    {
        FakeDaemon daemon(m_daemonBus, newName);
        QVERIFY(daemon.start());
        PowerProfile profile(m_clientBus, {newName, oldName});
        QTRY_VERIFY(profile.available());
        profile.setProfile(u"performance"_s);
        QTRY_COMPARE(profile.profile(), u"performance"_s);
        QCOMPARE(daemon.sets, QStringList{u"ActiveProfile=performance"_s});
        // A mode the daemon does not offer is not even asked for.
        daemon.offered = {u"power-saver"_s, u"balanced"_s};
        profile.setProfile(u"turbo"_s);
        QTest::qWait(100);
        QCOMPARE(daemon.sets.size(), 1);
        daemon.stop();
    }

    void aRefusedChangeIsSaidAndTheDaemonStaysTheTruth()
    {
        FakeDaemon daemon(m_daemonBus, newName);
        daemon.reject = true;
        QVERIFY(daemon.start());
        PowerProfile profile(m_clientBus, {newName, oldName});
        QTRY_VERIFY(profile.available());
        profile.setProfile(u"power-saver"_s);
        QTRY_VERIFY(profile.failed());
        QCOMPARE(profile.profile(), u"balanced"_s);
        // A later change that works ends the failure.
        daemon.reject = false;
        profile.setProfile(u"power-saver"_s);
        QTRY_COMPARE(profile.profile(), u"power-saver"_s);
        QVERIFY(!profile.failed());
        daemon.stop();
    }

    void withoutPerformanceItIsNotListed()
    {
        FakeDaemon daemon(m_daemonBus, newName);
        daemon.offered = {u"power-saver"_s, u"balanced"_s};
        QVERIFY(daemon.start());
        PowerProfile profile(m_clientBus, {newName, oldName});
        QTRY_VERIFY(profile.available());
        QCOMPARE(profile.profiles().size(), 2);
        QVERIFY(!profile.offers(u"performance"_s));
        QVERIFY(profile.performanceNote().isEmpty());
        daemon.stop();
    }

    void oneModeIsNothingToChooseFrom()
    {
        FakeDaemon daemon(m_daemonBus, newName);
        daemon.offered = {u"balanced"_s};
        QVERIFY(daemon.start());
        PowerProfile profile(m_clientBus, {newName, oldName});
        QTRY_COMPARE(profile.profile(), u"balanced"_s);
        QVERIFY(!profile.available());
        daemon.stop();
    }

    void performanceHeldBackIsExplainedInPlainWords()
    {
        FakeDaemon daemon(m_daemonBus, newName);
        daemon.degraded = u"lap-detected"_s;
        QVERIFY(daemon.start());
        PowerProfile profile(m_clientBus, {newName, oldName});
        QTRY_VERIFY(profile.available());
        QCOMPARE(profile.performanceNote(), u"Performance is limited because the computer seems to be on your lap."_s);
        daemon.degrade(u"high-operating-temperature"_s);
        // Given whenever turbo is off, also on a cold computer.
        QTRY_COMPARE(profile.performanceNote(), u"The processor's extra speed is off right now."_s);
        daemon.degrade(u"lap-detected"_s);
        QTRY_VERIFY(profile.performanceNote().contains(u"lap"_s));
        daemon.degrade(u"something-new"_s);
        QTRY_COMPARE(profile.performanceNote(), u"Performance is limited by the computer right now."_s);
        daemon.degrade(QString());
        QTRY_VERIFY(profile.performanceNote().isEmpty());
        daemon.stop();
    }

    void theOlderReasonIsUsedWhenTheNewerOneIsEmpty()
    {
        FakeDaemon daemon(m_daemonBus, newName);
        daemon.inhibited = u"high-operating-temperature"_s;
        QVERIFY(daemon.start());
        PowerProfile profile(m_clientBus, {newName, oldName});
        QTRY_VERIFY(profile.available());
        QVERIFY(!profile.performanceNote().isEmpty());
        daemon.stop();
    }

    void theOlderDaemonNameIsUsedWhenItIsTheOnlyOne()
    {
        FakeDaemon daemon(m_daemonBus, oldName);
        daemon.active = u"power-saver"_s;
        QVERIFY(daemon.start());
        PowerProfile profile(m_clientBus, {newName, oldName});
        QTRY_VERIFY(profile.available());
        QCOMPARE(profile.profile(), u"power-saver"_s);
        profile.setProfile(u"balanced"_s);
        QTRY_COMPARE(profile.profile(), u"balanced"_s);
        daemon.stop();
    }

    void aDaemonThatComesLateAndGoesIsFollowed()
    {
        PowerProfile profile(m_clientBus, {newName, oldName});
        QVERIFY(!profile.available());
        QVERIFY(profile.profile().isEmpty());
        FakeDaemon daemon(m_daemonBus, newName);
        daemon.active = u"performance"_s;
        QVERIFY(daemon.start());
        QTRY_COMPARE(profile.profile(), u"performance"_s);
        QVERIFY(profile.available());
        daemon.stop();
        QTRY_VERIFY(!profile.available());
        QVERIFY(profile.profile().isEmpty());
    }

    void everyModeHasAPlainNameAndEffect()
    {
        for (const QString &id : {u"power-saver"_s, u"balanced"_s, u"performance"_s}) {
            QVERIFY(!PowerProfile::nameOf(id).isEmpty());
            QVERIFY(PowerProfile::effectOf(id).endsWith(u'.'));
            // One line.
            QVERIFY(PowerProfile::effectOf(id).size() < 70);
        }
        QVERIFY(PowerProfile::noteFor(QString()).isEmpty());
    }
};

QTEST_MAIN(PowerProfileTest)
#include "powerprofiletest.moc"
