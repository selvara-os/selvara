/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <KConfigWatcher>
#include <KSharedConfig>

#include <QDateTime>
#include <QElapsedTimer>
#include <QHash>
#include <QObject>
#include <QPointer>
#include <QSet>
#include <QStringList>
#include <QThread>
#include <QTimer>
#include <QVariantList>

// The taskbar's widgets as the shell sees them: which are on the bar, the
// background applications' icons kept on the bar, and the two figures that
// need reading from disk (the free space and the next appointment). Those
// are read only while a widget that shows them says so, once a minute, on a
// thread of their own. With no widget on the bar nothing is read and no
// timer runs.
class TaskbarWidgetStore : public QObject
{
    Q_OBJECT
    Q_PROPERTY(QStringList ids READ ids NOTIFY idsChanged)
    // Every widget there is, in the order they are offered.
    Q_PROPERTY(QStringList allIds READ allIds CONSTANT)
    // The speed of the network cards now, "down" and "up" in bytes a second.
    // Empty until two readings; read every two seconds, only while watched.
    Q_PROPERTY(QVariantMap network READ network NOTIFY networkChanged)
    // Seconds since the computer started, read once a minute while watched.
    Q_PROPERTY(qint64 uptime READ uptime NOTIFY uptimeChanged)
    // The keys of the status icons kept on the bar; the others are in the
    // grid.
    Q_PROPERTY(QStringList trayPinned READ trayPinned NOTIFY trayPinnedChanged)
    // The drives, the one with the person's files first: "name", "path",
    // "size", "available" (bytes) and "percent" used. Empty until read.
    Q_PROPERTY(QVariantList disks READ disks NOTIFY disksChanged)
    // The next appointment of the local calendar within a week: "title",
    // "startMs". Empty when there is none.
    Q_PROPERTY(QVariantMap appointment READ appointment NOTIFY appointmentChanged)

public:
    struct Options {
        KSharedConfig::Ptr config;
        QString calendarDirectory;
        QString homeDirectory;
        int intervalMs = 60000;
        QString networkFile = QStringLiteral("/proc/net/dev");
        // A folder with one entry for each network card of the computer
        // itself has a "device" link inside.
        QString networkCards = QStringLiteral("/sys/class/net");
        QString uptimeFile = QStringLiteral("/proc/uptime");
        int networkIntervalMs = 2000;
    };

    static Options sessionOptions();
    explicit TaskbarWidgetStore(Options options, QObject *parent = nullptr);
    ~TaskbarWidgetStore() override;

    QStringList ids() const;
    QStringList trayPinned() const;
    QStringList allIds() const;
    QVariantMap network() const;
    qint64 uptime() const;
    QVariantList disks() const;
    QVariantMap appointment() const;
    QString calendarDirectory() const;
    Q_PROPERTY(QString calendarDirectory READ calendarDirectory CONSTANT)

    Q_INVOKABLE void setShown(const QString &id, bool shown);
    Q_INVOKABLE void setTrayPinned(const QString &key, bool pinned);
    // A widget or its popover shows "disk", "appointment", "network" or
    // "uptime", or no longer does. A viewer that is destroyed stops counting.
    Q_INVOKABLE void watch(QObject *viewer, const QString &what, bool on);
    // Makes the calendar folder, so that it can be opened.
    Q_INVOKABLE void ensureCalendarDirectory() const;

    bool watching(const QString &what) const;

Q_SIGNALS:
    void idsChanged();
    void trayPinnedChanged();
    void disksChanged();
    void appointmentChanged();
    void networkChanged();
    void uptimeChanged();

private:
    void reload();
    void refresh();
    void read(const QString &what);
    void follow();
    void readNetwork();
    void readUptime();

    Options m_options;
    KConfigWatcher::Ptr m_watcher;
    QStringList m_ids;
    QStringList m_pinned;
    QVariantList m_disks;
    QVariantMap m_appointment;
    QHash<QString, QSet<QObject *>> m_viewers;
    QHash<QString, QPointer<QThread>> m_readers;
    QHash<std::pair<QObject *, QString>, QMetaObject::Connection> m_gone;
    QTimer m_timer;
    QTimer m_networkTimer;
    QElapsedTimer m_networkClock;
    QHash<QString, QPair<quint64, quint64>> m_counters;
    QVariantMap m_network;
    qint64 m_uptime = 0;
};
