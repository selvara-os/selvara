/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "islandtimer.h"

#include <KLocalizedString>

#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusPendingCall>
#include <QDateTime>

#include <algorithm>

using namespace Qt::StringLiterals;

namespace
{
void notifyServer(const QString &title, const QString &body)
{
    const QString service = u"org.freedesktop.Notifications"_s;
    auto message = QDBusMessage::createMethodCall(service, u"/org/freedesktop/Notifications"_s, service, u"Notify"_s);
    message.setArguments({
        i18nc("@title the application sending the notification", "Timer"),
        uint(0),
        u"timer-symbolic"_s,
        title,
        body,
        QStringList(),
        QVariantMap{{u"urgency"_s, QVariant::fromValue(uchar(1))}},
        int(-1),
    });
    // Asynchronous: the notification server is this process.
    QDBusConnection::sessionBus().asyncCall(message);
}
}

IslandTimer::IslandTimer(QObject *parent, Clock clock, Notifier notifier)
    : QObject(parent)
    , m_clock(clock ? std::move(clock) : Clock([] {
        return QDateTime::currentMSecsSinceEpoch();
    }))
    , m_notifier(notifier ? std::move(notifier) : Notifier(notifyServer))
{
    m_tick.setSingleShot(true);
    m_tick.setTimerType(Qt::PreciseTimer);
    connect(&m_tick, &QTimer::timeout, this, &IslandTimer::update);
}

bool IslandTimer::running() const
{
    return m_end != 0;
}

int IslandTimer::remaining() const
{
    return m_remaining;
}

int IslandTimer::total() const
{
    return m_total;
}

bool IslandTimer::paused() const
{
    return m_paused;
}

QVariantList IslandTimer::presets() const
{
    return {1, 5, 10, 15, 30};
}

QString IslandTimer::endTitle()
{
    return i18nc("@title notification", "Time is up");
}

QString IslandTimer::endBody(int seconds)
{
    if (seconds > 0 && seconds % 60 == 0) {
        return i18ncp("@info notification", "Your 1-minute timer has ended.", "Your %1-minute timer has ended.", seconds / 60);
    }
    return i18nc("@info notification", "Your timer has ended.");
}

void IslandTimer::start(int seconds)
{
    if (seconds <= 0) {
        stop();
        return;
    }
    const bool wasRunning = running();
    const bool wasPaused = m_paused;
    m_paused = false;
    m_total = seconds;
    m_end = m_clock() + qint64(seconds) * 1000;
    if (!wasRunning) {
        Q_EMIT runningChanged();
    }
    if (wasPaused) {
        Q_EMIT pausedChanged();
    }
    update();
}

void IslandTimer::pause()
{
    if (!running() || m_paused) {
        return;
    }
    m_tick.stop();
    m_pausedLeft = std::max<qint64>(1, m_end - m_clock());
    m_paused = true;
    Q_EMIT pausedChanged();
}

void IslandTimer::resume()
{
    if (!running() || !m_paused) {
        return;
    }
    m_end = m_clock() + m_pausedLeft;
    m_paused = false;
    Q_EMIT pausedChanged();
    update();
}

void IslandTimer::addTime(int seconds)
{
    if (!running() || seconds <= 0) {
        return;
    }
    m_total += seconds;
    if (m_paused) {
        m_pausedLeft += qint64(seconds) * 1000;
        const int left = int((m_pausedLeft + 999) / 1000);
        if (left != m_remaining) {
            m_remaining = left;
            Q_EMIT remainingChanged();
        }
        Q_EMIT runningChanged();
        return;
    }
    m_end += qint64(seconds) * 1000;
    Q_EMIT runningChanged();
    update();
}

void IslandTimer::stop()
{
    if (!running()) {
        return;
    }
    m_tick.stop();
    m_end = 0;
    m_remaining = 0;
    const bool wasPaused = m_paused;
    m_paused = false;
    Q_EMIT remainingChanged();
    Q_EMIT runningChanged();
    if (wasPaused) {
        Q_EMIT pausedChanged();
    }
}

void IslandTimer::announce(const QString &title, const QString &body)
{
    m_notifier(title, body);
}

void IslandTimer::update()
{
    if (!running() || m_paused) {
        return;
    }
    const qint64 left = m_end - m_clock();
    if (left <= 0) {
        m_tick.stop();
        m_end = 0;
        m_remaining = 0;
        Q_EMIT remainingChanged();
        Q_EMIT runningChanged();
        Q_EMIT finished();
        m_notifier(endTitle(), endBody(m_total));
        return;
    }
    const int seconds = int((left + 999) / 1000);
    if (seconds != m_remaining) {
        m_remaining = seconds;
        Q_EMIT remainingChanged();
    }
    schedule();
}

void IslandTimer::schedule()
{
    // The next whole second of what is left, or the end itself.
    const qint64 left = m_end - m_clock();
    const qint64 toNext = left % 1000 == 0 ? 1000 : left % 1000;
    m_tick.start(int(qBound(qint64(1), toNext, qint64(1000))));
}
