/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <KConfigWatcher>
#include <KSharedConfig>
#include <QDateTime>
#include <QList>
#include <QObject>
#include <QTime>
#include <QTimer>

// The hours in which Do Not Disturb turns on by itself (Settings >
// Notifications), from @DISTRO_ID@rc [DoNotDisturbSchedule]: Enabled, From
// and To ("HH:mm"; a To at or before From ends the next day) and Days (the
// days a window starts on, 1 Monday to 7 Sunday). This class only says when
// the windows are; the shell turns Do Not Disturb on and off through
// libnotificationmanager, as the button of the Control Center does.
class DndSchedule : public QObject
{
    Q_OBJECT
    Q_PROPERTY(bool enabled READ enabled NOTIFY changed)
    // The hours in the language of the user: "22:00 to 07:00".
    Q_PROPERTY(QString summary READ summary NOTIFY changed)
    // The time as the Do Not Disturb checks of the shell read it: it moves
    // on every half minute while the schedule is on, so a window that ends
    // is noticed, and stays still otherwise.
    Q_PROPERTY(QDateTime now READ now NOTIFY nowChanged)

public:
    explicit DndSchedule(QObject *parent = nullptr);

    bool enabled() const;
    QString summary() const;
    QDateTime now() const;

    // The end of the window that holds the given moment, or an invalid
    // date when it is outside every window (or the schedule is off).
    Q_INVOKABLE QDateTime activeEnd(const QDateTime &now) const;
    // The next start or end of a window after the given moment; invalid
    // without any.
    Q_INVOKABLE QDateTime nextChange(const QDateTime &now) const;

    // The same, for any hours (the tests and the settings use these).
    static QDateTime activeEnd(const QDateTime &now, QTime from, QTime to, const QList<int> &days);
    static QDateTime nextChange(const QDateTime &now, QTime from, QTime to, const QList<int> &days);

Q_SIGNALS:
    void changed();
    void nowChanged();

private:
    QTime from() const;
    QTime to() const;
    QList<int> days() const;

    KSharedConfig::Ptr m_config;
    KConfigWatcher::Ptr m_watcher;
    QTimer m_clock;
    QDateTime m_now = QDateTime::currentDateTime();
};
