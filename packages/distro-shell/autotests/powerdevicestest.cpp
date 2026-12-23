/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "powerdevices.h"

#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusObjectPath>
#include <QDBusVirtualObject>
#include <QSignalSpy>
#include <QTest>

using namespace Qt::StringLiterals;

namespace
{
const QString base = u"/org/freedesktop/UPower/devices/"_s;

// What UPower says for the Logitech receiver of the owner's mouse, as read
// from the system bus (GetAll of org.freedesktop.UPower.Device): hidpp_battery_0,
// 6 percent, discharging.
QVariantMap mouse(double percent = 6, uint state = 2)
{
    return {{u"NativePath"_s, u"hidpp_battery_0"_s}, {u"Vendor"_s, QString()}, {u"Model"_s, u"Logitech G502"_s},
            {u"Serial"_s, u"b8-4f-68-39"_s}, {u"Type"_s, 5u}, {u"PowerSupply"_s, false}, {u"Percentage"_s, percent},
            {u"IsPresent"_s, true}, {u"State"_s, state}, {u"IsRechargeable"_s, true}, {u"WarningLevel"_s, 3u},
            {u"BatteryLevel"_s, 1u}, {u"IconName"_s, u"battery-caution-symbolic"_s}};
}

QVariantMap device(uint type, double percent, const QString &model = QString(), uint state = 2)
{
    QVariantMap properties = mouse(percent, state);
    properties.insert(u"Type"_s, type);
    properties.insert(u"Model"_s, model);
    return properties;
}

QVariantMap entryAt(const QVariantList &list, int index)
{
    return list.at(index).toMap();
}

// A device of the power service of its own, on the test's bus. It is a
// virtual object: Qt answers org.freedesktop.DBus.Properties itself for
// ordinary objects, and only knows the interfaces they declare.
class FakeDevice : public QDBusVirtualObject
{
public:
    explicit FakeDevice(const QVariantMap &properties)
        : properties(properties)
    {
    }
    QVariantMap properties;

    QString introspect(const QString &) const override
    {
        return {};
    }
    bool handleMessage(const QDBusMessage &message, const QDBusConnection &connection) override
    {
        if (message.interface() != "org.freedesktop.DBus.Properties"_L1 || message.member() != "GetAll"_L1) {
            return false;
        }
        const bool device = message.arguments().value(0).toString() == "org.freedesktop.UPower.Device"_L1;
        return connection.send(message.createReply(QVariant::fromValue(device ? properties : QVariantMap())));
    }
};

class FakeUPower : public QObject
{
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "org.freedesktop.UPower")
public:
    QStringList paths;
public Q_SLOTS:
    Q_SCRIPTABLE QList<QDBusObjectPath> EnumerateDevices()
    {
        QList<QDBusObjectPath> out;
        for (const QString &path : std::as_const(paths)) {
            out.append(QDBusObjectPath(path));
        }
        return out;
    }
Q_SIGNALS:
    Q_SCRIPTABLE void DeviceAdded(const QDBusObjectPath &device);
    Q_SCRIPTABLE void DeviceRemoved(const QDBusObjectPath &device);
};

class FakeNotifications : public QObject
{
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "org.freedesktop.Notifications")
public:
    QList<QStringList> notices;
public Q_SLOTS:
    Q_SCRIPTABLE uint Notify(const QString &, uint, const QString &icon, const QString &title, const QString &body, const QStringList &,
                             const QVariantMap &, int)
    {
        notices.append({icon, title, body});
        return 1;
    }
};
}

// The batteries of what is plugged in or paired (ADR-0937).
class PowerDevicesTest : public QObject
{
    Q_OBJECT

private Q_SLOTS:
    void theOwnersMouseIsListed()
    {
        const QVariantMap entry = PowerDevices::describe(base + u"battery_hidpp_battery_0"_s, mouse());
        QVERIFY(!entry.isEmpty());
        QCOMPARE(entry.value(u"name"_s).toString(), u"Logitech G502"_s);
        QCOMPARE(entry.value(u"kind"_s).toString(), u"mouse"_s);
        QCOMPARE(entry.value(u"kindName"_s).toString(), u"Mouse"_s);
        QCOMPARE(entry.value(u"icon"_s).toString(), u"input-mouse"_s);
        QCOMPARE(entry.value(u"percent"_s).toInt(), 6);
        QVERIFY(entry.value(u"low"_s).toBool());
        QVERIFY(!entry.value(u"charging"_s).toBool());
        QVERIFY(!entry.value(u"coarse"_s).toBool());
        QCOMPARE(entry.value(u"source"_s).toString(), u"upower"_s);
        // The serial is not an address.
        QCOMPARE(entry.value(u"address"_s).toString(), QString());
    }

    // Exactly what UPower says for the owner's Galaxy Buds on 12 December 2026
    // (GetAll of org.freedesktop.UPower.Device, read from the system bus):
    // a headset (type 17) that is not a power supply, with no state and no
    // coarse level, 42 percent. The widget said "No batteries" for it.
    void theOwnersBudsAreListed()
    {
        const QVariantMap buds{{u"NativePath"_s, u"/org/bluez/hci0/dev_2C_DA_46_9A_92_A0"_s}, {u"Vendor"_s, QString()},
                               {u"Model"_s, u"Buds3 FE di Davide"_s}, {u"Serial"_s, u"2C:DA:46:9A:92:A0"_s}, {u"Type"_s, 17u},
                               {u"PowerSupply"_s, false}, {u"Percentage"_s, 42.0}, {u"IsPresent"_s, true}, {u"State"_s, 0u},
                               {u"IsRechargeable"_s, false}, {u"WarningLevel"_s, 1u}, {u"BatteryLevel"_s, 1u},
                               {u"IconName"_s, u"battery-missing-symbolic"_s}};
        const QVariantMap entry = PowerDevices::describe(base + u"headset_dev_2C_DA_46_9A_92_A0"_s, buds);
        QVERIFY(!entry.isEmpty());
        QCOMPARE(entry.value(u"name"_s).toString(), u"Buds3 FE di Davide"_s);
        QCOMPARE(entry.value(u"kind"_s).toString(), u"headset"_s);
        QCOMPARE(entry.value(u"percent"_s).toInt(), 42);
        QVERIFY(!entry.value(u"coarse"_s).toBool());
        QCOMPARE(entry.value(u"address"_s).toString(), u"2C:DA:46:9A:92:A0"_s);
    }

    void whatIsNotAPeripheralIsLeftOut()
    {
        // The laptop's own battery is shown as the computer's.
        QVariantMap laptop = device(2, 80, u"42T4568"_s);
        laptop.insert(u"PowerSupply"_s, true);
        QVERIFY(PowerDevices::describe(base + u"battery_BAT0"_s, laptop).isEmpty());
        // Mains power, the sum of the batteries, a device that is not there,
        // and one that says nothing.
        QVERIFY(PowerDevices::describe(base + u"line_power_AC"_s, device(1, 0)).isEmpty());
        QVERIFY(PowerDevices::describe(base + u"DisplayDevice"_s, device(2, 50)).isEmpty());
        QVariantMap absent = mouse();
        absent.insert(u"IsPresent"_s, false);
        QVERIFY(PowerDevices::describe(base + u"battery_x"_s, absent).isEmpty());
        QVariantMap silent = device(5, 0, u"Mouse"_s, 0);
        QVERIFY(PowerDevices::describe(base + u"battery_y"_s, silent).isEmpty());
        // A device that is empty says so with its state.
        QVariantMap empty = device(5, 0, u"Mouse"_s, 3);
        QCOMPARE(PowerDevices::describe(base + u"battery_z"_s, empty).value(u"percent"_s).toInt(), 0);
    }

    void aPowerBackupIsListedAlthoughItPowersTheComputer()
    {
        QVariantMap ups = device(3, 90, u"Back-UPS"_s);
        ups.insert(u"PowerSupply"_s, true);
        const QVariantMap entry = PowerDevices::describe(base + u"ups_hiddev0"_s, ups);
        QCOMPARE(entry.value(u"kind"_s).toString(), u"backup"_s);
        QCOMPARE(entry.value(u"kindName"_s).toString(), u"Power Backup"_s);
    }

    void kindsGetNamesAndIcons()
    {
        struct Case {
            uint type;
            const char *kind;
            const char *name;
            const char *icon;
        };
        const Case cases[] = {{5, "mouse", "Mouse", "input-mouse"},
                              {6, "keyboard", "Keyboard", "input-keyboard"},
                              {12, "controller", "Game Controller", "input-gaming"},
                              {17, "headset", "Headset", "audio-headset"},
                              {19, "headphones", "Headphones", "audio-headphones"},
                              {18, "speaker", "Speaker", "audio-speakers"},
                              {8, "phone", "Phone", "smartphone"},
                              {7, "phone", "Phone", "smartphone"},
                              {10, "tablet", "Tablet", "input-tablet"},
                              {13, "pen", "Pen", "input-tablet"},
                              {14, "touchpad", "Touchpad", "input-touchpad"},
                              {22, "remote", "Remote Control", "preferences-desktop-peripherals"},
                              {26, "other", "Device", "preferences-desktop-peripherals"}};
        for (const Case &c : cases) {
            // A device with no name is called by its kind.
            const QVariantMap entry = PowerDevices::describe(base + u"battery_k"_s, device(c.type, 50));
            QVERIFY2(!entry.isEmpty(), c.kind);
            QCOMPARE(entry.value(u"kind"_s).toString(), QString::fromLatin1(c.kind));
            QCOMPARE(entry.value(u"name"_s).toString(), QString::fromLatin1(c.name));
            QCOMPARE(entry.value(u"icon"_s).toString(), QString::fromLatin1(c.icon));
        }
    }

    void aLevelInStepsIsMarkedAsApproximate()
    {
        QVariantMap headset = device(17, 55, u"Headset"_s);
        headset.insert(u"BatteryLevel"_s, 6u);
        QVERIFY(PowerDevices::describe(base + u"battery_h"_s, headset).value(u"coarse"_s).toBool());
        // Only a coarse level and a percentage of nothing: still listed.
        headset.insert(u"Percentage"_s, 0.0);
        headset.insert(u"State"_s, 0u);
        QVERIFY(!PowerDevices::describe(base + u"battery_h"_s, headset).isEmpty());
    }

    void aBluetoothDeviceKeepsItsAddress()
    {
        QVariantMap pad = device(12, 70, u"Wireless Controller"_s);
        pad.insert(u"NativePath"_s, u"/org/bluez/hci0/dev_A4_C1_38_12_34_56"_s);
        QCOMPARE(PowerDevices::describe(base + u"gaming_input_dev"_s, pad).value(u"address"_s).toString(), u"A4:C1:38:12:34:56"_s);
        QVariantMap other = device(12, 70, u"Wireless Controller"_s);
        other.insert(u"Serial"_s, u"a4:c1:38:12:34:57"_s);
        QCOMPARE(PowerDevices::describe(base + u"gaming_input_dev2"_s, other).value(u"address"_s).toString(), u"A4:C1:38:12:34:57"_s);
    }

    void chargingIsNotLow()
    {
        const QVariantMap entry = PowerDevices::describe(base + u"battery_c"_s, mouse(6, 1));
        QVERIFY(entry.value(u"charging"_s).toBool());
        QVERIFY(!entry.value(u"low"_s).toBool());
    }

    void bluezIconsGiveKinds()
    {
        QCOMPARE(PowerDevices::kindFromBluezIcon(u"input-mouse"_s), u"mouse"_s);
        QCOMPARE(PowerDevices::kindFromBluezIcon(u"audio-headset"_s), u"headset"_s);
        QCOMPARE(PowerDevices::kindFromBluezIcon(u"audio-card"_s), u"speaker"_s);
        QCOMPARE(PowerDevices::kindFromBluezIcon(u"phone"_s), u"phone"_s);
        QCOMPARE(PowerDevices::kindFromBluezIcon(QString()), u"other"_s);
    }

    void upowerAndBluetoothAreListedTogether()
    {
        PowerDevices devices(false);
        devices.apply(base + u"battery_hidpp_battery_0"_s, mouse());
        QVariantMap pad = device(12, 40, u"Wireless Controller"_s);
        pad.insert(u"NativePath"_s, u"/org/bluez/hci0/dev_A4_C1_38_12_34_56"_s);
        devices.apply(base + u"gaming_input_dev"_s, pad);

        const QVariantList bluetooth = {
            QVariantMap{{u"name"_s, u"Wireless Controller"_s}, {u"address"_s, u"A4:C1:38:12:34:56"_s}, {u"percent"_s, 40}, {u"coarse"_s, true},
                        {u"icon"_s, u"input-gaming"_s}},
            QVariantMap{{u"name"_s, QString()}, {u"address"_s, u"11:22:33:44:55:66"_s}, {u"percent"_s, 90}, {u"coarse"_s, false}, {u"icon"_s, QString()}},
            QVariantMap{{u"name"_s, u"Earbuds"_s}, {u"address"_s, u"AA:BB:CC:DD:EE:FF"_s}, {u"percent"_s, 80}, {u"coarse"_s, true},
                        {u"icon"_s, u"audio-headset"_s}}};
        const QVariantList all = devices.combine(bluetooth);
        // The controller is listed once (as BlueZ gives it), the mouse from
        // UPower comes first with the lowest level.
        QCOMPARE(all.size(), 4);
        QCOMPARE(entryAt(all, 0).value(u"name"_s).toString(), u"Logitech G502"_s);
        QCOMPARE(entryAt(all, 1).value(u"name"_s).toString(), u"Wireless Controller"_s);
        QCOMPARE(entryAt(all, 1).value(u"source"_s).toString(), u"bluetooth"_s);
        QVERIFY(entryAt(all, 1).value(u"coarse"_s).toBool());
        QCOMPARE(entryAt(all, 1).value(u"icon"_s).toString(), u"input-gaming"_s);
        QCOMPARE(entryAt(all, 2).value(u"name"_s).toString(), u"Earbuds"_s);
        // A Bluetooth device without a name still has a row.
        QCOMPARE(entryAt(all, 3).value(u"name"_s).toString(), u"Bluetooth Device"_s);
        // Without UPower's devices: the same Bluetooth rows.
        PowerDevices none(false);
        QCOMPARE(none.combine(bluetooth).size(), 3);
        QCOMPARE(none.combine({}).size(), 0);
    }

    void aLowDeviceIsToldOnce()
    {
        PowerDevices devices(false);
        QSignalSpy told(&devices, &PowerDevices::lowLevel);
        const QString path = base + u"battery_hidpp_battery_0"_s;
        devices.apply(path, mouse(18));
        QCOMPARE(told.count(), 1);
        QCOMPARE(told.at(0).at(0).toString(), u"Logitech G502"_s);
        QCOMPARE(told.at(0).at(1).toInt(), 18);
        QCOMPARE(told.at(0).at(2).toString(), u"mouse"_s);
        // Lower still, and the same list read again: not again.
        devices.apply(path, mouse(12));
        devices.apply(path, mouse(12));
        devices.combine({});
        QCOMPARE(told.count(), 1);
        // Charging arms it again: the next time it runs low is told.
        devices.apply(path, mouse(25, 1));
        devices.apply(path, mouse(18));
        QCOMPARE(told.count(), 2);
        // Rising a little (not above 30) does not.
        devices.apply(path, mouse(28));
        devices.apply(path, mouse(15));
        QCOMPARE(told.count(), 2);
        // Well charged, then low again.
        devices.apply(path, mouse(80));
        devices.apply(path, mouse(15));
        QCOMPARE(told.count(), 3);
    }

    void aDeviceLeavingIsRemoved()
    {
        PowerDevices devices(false);
        QSignalSpy changed(&devices, &PowerDevices::changed);
        const QString path = base + u"battery_hidpp_battery_0"_s;
        devices.apply(path, mouse());
        QTRY_COMPARE(changed.count(), 1);
        QCOMPARE(devices.devices().size(), 1);
        // The same reading again changes nothing.
        devices.apply(path, mouse());
        QTest::qWait(150);
        QCOMPARE(changed.count(), 1);
        devices.drop(path);
        QTRY_COMPARE(changed.count(), 2);
        QVERIFY(devices.devices().isEmpty());
        // A device that stops reporting a level leaves the list too.
        devices.apply(path, mouse());
        QVariantMap gone = mouse();
        gone.insert(u"IsPresent"_s, false);
        devices.apply(path, gone);
        QVERIFY(devices.devices().isEmpty());
    }

    // The D-Bus side, on a bus of the test's own.
    void readsThePowerServiceAndFollowsIt()
    {
        if (qEnvironmentVariableIsEmpty("POWERDEVICES_PRIVATE_BUS")) {
            QSKIP("needs a bus of its own (dbus-run-session)");
        }
        // The services are on a connection of their own, so that every call
        // and signal really crosses the bus.
        QDBusConnection bus = QDBusConnection::connectToBus(QDBusConnection::SessionBus, u"fake-services"_s);
        QVERIFY(bus.isConnected());

        FakeUPower upower;
        const QString mousePath = base + u"battery_hidpp_battery_0"_s;
        const QString laptopPath = base + u"battery_BAT0"_s;
        QVariantMap laptop = device(2, 55, u"42T4568"_s);
        laptop.insert(u"PowerSupply"_s, true);
        FakeDevice mouseDevice(mouse(6));
        FakeDevice laptopDevice(laptop);
        upower.paths = {mousePath, laptopPath, base + u"DisplayDevice"_s};
        FakeDevice displayDevice(device(0, 0));
        FakeNotifications notifications;
        QVERIFY(bus.registerObject(u"/org/freedesktop/UPower"_s, &upower, QDBusConnection::ExportScriptableContents));
        QVERIFY(bus.registerVirtualObject(mousePath, &mouseDevice));
        QVERIFY(bus.registerVirtualObject(laptopPath, &laptopDevice));
        QVERIFY(bus.registerVirtualObject(base + u"DisplayDevice"_s, &displayDevice));
        QVERIFY(bus.registerObject(u"/org/freedesktop/Notifications"_s, &notifications, QDBusConnection::ExportScriptableSlots));
        QVERIFY(bus.registerService(u"org.freedesktop.UPower"_s));
        QVERIFY(bus.registerService(u"org.freedesktop.Notifications"_s));

        PowerDevices devices(true, QDBusConnection::sessionBus(), QDBusConnection::sessionBus());
        // Read at the start: the mouse only; and told of, in words.
        QTRY_COMPARE(devices.devices().size(), 1);
        QCOMPARE(entryAt(devices.devices(), 0).value(u"name"_s).toString(), u"Logitech G502"_s);
        QTRY_COMPARE(notifications.notices.size(), 1);
        QCOMPARE(notifications.notices.at(0).at(0), u"input-mouse"_s);
        QCOMPARE(notifications.notices.at(0).at(1), u"Logitech G502 needs charging"_s);
        QCOMPARE(notifications.notices.at(0).at(2), u"Logitech G502 has 6% left. Charge it soon."_s);

        // A keyboard is plugged in.
        FakeDevice keyboard(device(6, 80, u"K380"_s));
        const QString keyboardPath = base + u"keyboard_hid"_s;
        QVERIFY(bus.registerVirtualObject(keyboardPath, &keyboard));
        Q_EMIT upower.DeviceAdded(QDBusObjectPath(keyboardPath));
        QTRY_COMPARE(devices.devices().size(), 2);

        // The mouse is charged: the device says so on its own path.
        mouseDevice.properties = mouse(100, 4);
        QDBusMessage changed = QDBusMessage::createSignal(mousePath, u"org.freedesktop.DBus.Properties"_s, u"PropertiesChanged"_s);
        changed << u"org.freedesktop.UPower.Device"_s << QVariantMap{{u"Percentage"_s, 100.0}} << QStringList();
        QVERIFY(bus.send(changed));
        QTRY_COMPARE(entryAt(devices.devices(), 1).value(u"percent"_s).toInt(), 100);
        // A change of the time alone is not read again.
        mouseDevice.properties = mouse(50, 4);
        QDBusMessage tick = QDBusMessage::createSignal(mousePath, u"org.freedesktop.DBus.Properties"_s, u"PropertiesChanged"_s);
        tick << u"org.freedesktop.UPower.Device"_s << QVariantMap{{u"UpdateTime"_s, quint64(1)}} << QStringList();
        QVERIFY(bus.send(tick));
        QTest::qWait(300);
        QCOMPARE(entryAt(devices.devices(), 1).value(u"percent"_s).toInt(), 100);

        // The keyboard is unplugged.
        Q_EMIT upower.DeviceRemoved(QDBusObjectPath(keyboardPath));
        QTRY_COMPARE(devices.devices().size(), 1);
        QCOMPARE(notifications.notices.size(), 1);
        bus.unregisterService(u"org.freedesktop.UPower"_s);
        bus.unregisterService(u"org.freedesktop.Notifications"_s);
        QDBusConnection::disconnectFromBus(u"fake-services"_s);
    }
};

QTEST_GUILESS_MAIN(PowerDevicesTest)
#include "powerdevicestest.moc"
