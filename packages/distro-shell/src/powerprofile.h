/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <QDBusConnection>
#include <QObject>
#include <QStringList>
#include <QTimer>
#include <QVariantList>
#include <QVariantMap>

class QDBusServiceWatcher;

// The power mode of the computer (Power saver, Balanced, Performance), read
// from and set through power-profiles-daemon on the system bus (ADR-0945).
// The daemon is the one place the mode lives: whoever changes it (the
// Control Center, Settings, powerprofilesctl, the taskbar icon), every
// reader hears of it at once through the daemon's PropertiesChanged.
//
// A newer daemon answers as org.freedesktop.UPower.PowerProfiles, an older
// one as net.hadess.PowerProfiles; the first that is on the bus is used,
// and the other is taken when it goes away. Only the modes the daemon offers
// are listed.
class PowerProfile : public QObject
{
    Q_OBJECT
    // The daemon is there and offers at least two modes to choose from.
    Q_PROPERTY(bool available READ available NOTIFY changed)
    // "power-saver", "balanced" or "performance"; empty before the daemon
    // has answered.
    Q_PROPERTY(QString profile READ profile NOTIFY changed)
    // The modes on offer, in the order Power saver, Balanced, Performance:
    // maps with "id", "name" (plain words) and "effect" (one line).
    Q_PROPERTY(QVariantList profiles READ profiles NOTIFY changed)
    // Where the current mode is in profiles, or -1.
    Q_PROPERTY(int currentIndex READ currentIndex NOTIFY changed)
    // Why Performance is held back right now, in plain words; empty when it
    // is not.
    Q_PROPERTY(QString performanceNote READ performanceNote NOTIFY changed)
    // A change was refused or did not work; clears itself after a few
    // seconds.
    Q_PROPERTY(bool failed READ failed NOTIFY failedChanged)

public:
    // The system bus, whichever of the two daemon names is on it.
    explicit PowerProfile(QObject *parent = nullptr);
    // Another bus and other names (tests): a service name is also the name of
    // its interface, and its object path follows from it.
    PowerProfile(const QDBusConnection &bus, const QStringList &services, QObject *parent = nullptr);

    bool available() const;
    QString profile() const;
    QVariantList profiles() const;
    int currentIndex() const;
    QString performanceNote() const;
    bool failed() const;
    // Whether the daemon offers this mode.
    bool offers(const QString &id) const;
    // Asks the daemon for a mode; the change shows when the daemon says so.
    Q_INVOKABLE void setProfile(const QString &id);

    // The words of the interface for a mode and for the daemon's reasons.
    static QString nameOf(const QString &id);
    static QString effectOf(const QString &id);
    // A reason the daemon gives for Performance being held back
    // ("lap-detected", "high-operating-temperature", anything else) in plain
    // words; empty for no reason.
    static QString noteFor(const QString &reason);

Q_SIGNALS:
    void changed();
    void failedChanged();

private Q_SLOTS:
    void onPropertiesChanged(const QString &interface, const QVariantMap &changed, const QStringList &invalidated);
    void pickService();

private:
    void read();
    void apply(const QVariantMap &properties);
    void setFailed(bool failed);
    QString path() const;

    QDBusConnection m_bus;
    QStringList m_services;
    QString m_service;
    QDBusServiceWatcher *m_watcher = nullptr;
    QTimer m_failedTimer;
    QString m_profile;
    // The modes offered, in the daemon's order.
    QStringList m_offered;
    QString m_degraded;
    bool m_failed = false;
};
