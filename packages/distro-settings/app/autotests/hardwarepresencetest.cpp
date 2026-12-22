// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "hardwarepresence.h"

#include <QDBusConnection>
#include <QDBusObjectPath>
#include <QDir>
#include <QFile>
#include <QSignalSpy>
#include <QTemporaryDir>
#include <QTest>

using namespace Qt::StringLiterals;

class FakeUPower : public QObject
{
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "org.freedesktop.UPower")
public:
    QList<QDBusObjectPath> devices;
public Q_SLOTS:
    QList<QDBusObjectPath> EnumerateDevices()
    {
        return devices;
    }
Q_SIGNALS:
    void DeviceAdded(const QDBusObjectPath &device);
};

class FakeDevice : public QObject
{
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "org.freedesktop.UPower.Device")
    Q_PROPERTY(uint Type MEMBER type)
    Q_PROPERTY(bool PowerSupply MEMBER supply)
public:
    uint type = 0;
    bool supply = false;
};

class FakeInputManager : public QObject
{
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "org.kde.KWin.InputDeviceManager")
    Q_PROPERTY(QStringList devicesSysNames MEMBER names)
public:
    QStringList names;
Q_SIGNALS:
    void deviceAdded(const QString &name);
};

class FakeInput : public QObject
{
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "org.kde.KWin.InputDevice")
    Q_PROPERTY(bool touchpad MEMBER touchpad)
public:
    bool touchpad = false;
};

class HardwarePresenceTest : public QObject
{
    Q_OBJECT

    const QString batteryPage = u"kcm_@DISTRO_ID@_battery"_s;
    const QString trackpadPage = u"kcm_@DISTRO_ID@_trackpad"_s;

private Q_SLOTS:
    void onlyABatteryOfTheComputerCounts()
    {
        QVERIFY(HardwarePresence::isSystemBattery({{u"Type"_s, 2u}, {u"PowerSupply"_s, true}}));
        // A mouse (kind 5), and a battery that does not supply the computer.
        QVERIFY(!HardwarePresence::isSystemBattery({{u"Type"_s, 5u}, {u"PowerSupply"_s, false}}));
        QVERIFY(!HardwarePresence::isSystemBattery({{u"Type"_s, 2u}, {u"PowerSupply"_s, false}}));

        QTemporaryDir sys;
        const auto supply = [&sys](const QString &name, const QByteArray &type, const QByteArray &scope) {
            QDir(sys.path()).mkdir(name);
            QFile file(sys.filePath(name + u"/type"_s));
            QVERIFY(file.open(QIODevice::WriteOnly));
            file.write(type);
            if (!scope.isEmpty()) {
                QFile value(sys.filePath(name + u"/scope"_s));
                QVERIFY(value.open(QIODevice::WriteOnly));
                value.write(scope);
            }
        };
        supply(u"AC"_s, "Mains\n", {});
        supply(u"hidpp_battery_0"_s, "Battery\n", "Device\n");
        QVERIFY(!HardwarePresence::sysfsHasBattery(sys.path()));
        supply(u"BAT0"_s, "Battery\n", {});
        QVERIFY(HardwarePresence::sysfsHasBattery(sys.path()));
    }

    // A desktop with a wireless mouse, then a battery and a touchpad plugged
    // in: the pages come with them.
    void pagesFollowTheHardware()
    {
        QDBusConnection bus = QDBusConnection::sessionBus();
        if (!bus.isConnected()) {
            QSKIP("no session bus");
        }
        if (!bus.registerService(u"org.freedesktop.UPower"_s) || !bus.registerService(u"org.kde.KWin"_s)) {
            QSKIP("the services have their real owners here");
        }
        const auto all = QDBusConnection::ExportAllSlots | QDBusConnection::ExportAllSignals | QDBusConnection::ExportAllProperties;
        FakeUPower upower;
        FakeDevice mouse;
        mouse.type = 5;
        upower.devices = {QDBusObjectPath(u"/d/mouse"_s)};
        FakeInputManager manager;
        manager.names = {u"event1"_s};
        FakeInput pointer;
        QVERIFY(bus.registerObject(u"/org/freedesktop/UPower"_s, &upower, all));
        QVERIFY(bus.registerObject(u"/d/mouse"_s, &mouse, all));
        QVERIFY(bus.registerObject(u"/org/kde/KWin/InputDevice"_s, &manager, all));
        QVERIFY(bus.registerObject(u"/org/kde/KWin/InputDevice/event1"_s, &pointer, all));

        HardwarePresence presence(nullptr, bus, bus, u"/nonexistent"_s);
        QVERIFY(!presence.pageAvailable(batteryPage));
        QVERIFY(!presence.pageAvailable(trackpadPage));
        QVERIFY(presence.pageAvailable(u"kcm_powerdevilprofilesconfig"_s));

        QSignalSpy changed(&presence, &HardwarePresence::changed);
        FakeDevice battery;
        battery.type = 2;
        battery.supply = true;
        FakeInput touchpad;
        touchpad.touchpad = true;
        QVERIFY(bus.registerObject(u"/d/battery"_s, &battery, all));
        QVERIFY(bus.registerObject(u"/org/kde/KWin/InputDevice/event2"_s, &touchpad, all));
        upower.devices.append(QDBusObjectPath(u"/d/battery"_s));
        manager.names.append(u"event2"_s);
        presence.refresh();
        QCOMPARE(changed.size(), 1);
        QVERIFY(presence.pageAvailable(batteryPage));
        QVERIFY(presence.pageAvailable(trackpadPage));
    }
};

QTEST_GUILESS_MAIN(HardwarePresenceTest)

#include "hardwarepresencetest.moc"
