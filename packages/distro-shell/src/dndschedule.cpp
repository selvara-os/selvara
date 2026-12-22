/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "dndschedule.h"

#include <KConfigGroup>
#include <KLocalizedString>

#include <QLocale>
#include <QTimeZone>

using namespace Qt::StringLiterals;

namespace
{
const QList<int> everyDay = {1, 2, 3, 4, 5, 6, 7};

QDateTime at(const QDate &date, QTime time, const QDateTime &like)
{
    return QDateTime(date, time, like.timeRepresentation());
}

// The windows that start on the days around the given moment: yesterday
// and the next eight days are enough to find the window that holds it and
// the next change.
struct Window {
    QDateTime start;
    QDateTime end;
};
QList<Window> windowsAround(const QDateTime &now, QTime from, QTime to, const QList<int> &days)
{
    QList<Window> windows;
    if (from == to || !from.isValid() || !to.isValid()) {
        return windows;
    }
    for (int offset = -1; offset <= 8; ++offset) {
        const QDate day = now.date().addDays(offset);
        if (!days.contains(day.dayOfWeek())) {
            continue;
        }
        const QDateTime start = at(day, from, now);
        const QDateTime end = at(to > from ? day : day.addDays(1), to, now);
        windows.append({start, end});
    }
    return windows;
}
}

DndSchedule::DndSchedule(QObject *parent)
    : QObject(parent)
    , m_config(KSharedConfig::openConfig(u"@DISTRO_ID@rc"_s))
    , m_watcher(KConfigWatcher::create(m_config))
{
    m_clock.setInterval(30000);
    connect(&m_clock, &QTimer::timeout, this, [this] {
        m_now = QDateTime::currentDateTime();
        Q_EMIT nowChanged();
    });
    m_clock.setTimerType(Qt::VeryCoarseTimer);
    if (enabled()) {
        m_clock.start();
    }
    connect(m_watcher.data(), &KConfigWatcher::configChanged, this, [this](const KConfigGroup &group) {
        if (group.name() == u"DoNotDisturbSchedule"_s) {
            m_now = QDateTime::currentDateTime();
            if (enabled()) {
                m_clock.start();
            } else {
                m_clock.stop();
            }
            Q_EMIT nowChanged();
            Q_EMIT changed();
        }
    });
}

QDateTime DndSchedule::now() const
{
    return m_now;
}

bool DndSchedule::enabled() const
{
    return m_config->group(u"DoNotDisturbSchedule"_s).readEntry("Enabled", false);
}

QTime DndSchedule::from() const
{
    return QTime::fromString(m_config->group(u"DoNotDisturbSchedule"_s).readEntry("From", u"22:00"_s), u"HH:mm"_s);
}

QTime DndSchedule::to() const
{
    return QTime::fromString(m_config->group(u"DoNotDisturbSchedule"_s).readEntry("To", u"07:00"_s), u"HH:mm"_s);
}

QList<int> DndSchedule::days() const
{
    const KConfigGroup group = m_config->group(u"DoNotDisturbSchedule"_s);
    if (!group.hasKey("Days")) {
        return everyDay;
    }
    QList<int> days;
    for (int day : group.readEntry("Days", QList<int>())) {
        if (day >= 1 && day <= 7 && !days.contains(day)) {
            days.append(day);
        }
    }
    return days;
}

QString DndSchedule::summary() const
{
    const QLocale locale;
    return i18nc("@info:status the hours of scheduled Do Not Disturb, from the first time to the second", "%1 to %2",
                 locale.toString(from(), QLocale::ShortFormat),
                 locale.toString(to(), QLocale::ShortFormat));
}

QDateTime DndSchedule::activeEnd(const QDateTime &now) const
{
    return enabled() ? activeEnd(now, from(), to(), days()) : QDateTime();
}

QDateTime DndSchedule::nextChange(const QDateTime &now) const
{
    return enabled() ? nextChange(now, from(), to(), days()) : QDateTime();
}

QDateTime DndSchedule::activeEnd(const QDateTime &now, QTime from, QTime to, const QList<int> &days)
{
    QDateTime end;
    for (const Window &window : windowsAround(now, from, to, days)) {
        // Windows that overlap (a long one and the next day's) hold the
        // moment together: the latest end wins.
        if (window.start <= now && now < window.end && (!end.isValid() || window.end > end)) {
            end = window.end;
        }
    }
    return end;
}

QDateTime DndSchedule::nextChange(const QDateTime &now, QTime from, QTime to, const QList<int> &days)
{
    QDateTime next;
    for (const Window &window : windowsAround(now, from, to, days)) {
        for (const QDateTime &moment : {window.start, window.end}) {
            if (moment > now && (!next.isValid() || moment < next)) {
                next = moment;
            }
        }
    }
    return next;
}
