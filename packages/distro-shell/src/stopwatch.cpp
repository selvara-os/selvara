/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "stopwatch.h"

#include <QDateTime>

#include <algorithm>

using namespace Qt::StringLiterals;

Stopwatch::Stopwatch(QObject *parent, Clock clock)
    : QObject(parent)
    , m_clock(clock ? std::move(clock) : Clock([] {
        return QDateTime::currentMSecsSinceEpoch();
    }))
{
    m_tick.setInterval(250);
    m_tick.setTimerType(Qt::PreciseTimer);
    connect(&m_tick, &QTimer::timeout, this, &Stopwatch::refresh);
}

bool Stopwatch::running() const
{
    return m_running;
}

bool Stopwatch::hasTime() const
{
    return m_running || m_counted > 0;
}

int Stopwatch::seconds() const
{
    return m_seconds;
}

QString Stopwatch::text() const
{
    return clockText(m_seconds);
}

QString Stopwatch::clockText(int seconds)
{
    const int whole = std::max(0, seconds);
    const int minutes = whole / 60;
    return u"%1:%2"_s.arg(minutes, 2, 10, QChar(u'0')).arg(whole % 60, 2, 10, QChar(u'0'));
}

qint64 Stopwatch::elapsed() const
{
    const qint64 running = m_running ? std::max<qint64>(0, m_clock() - m_since) : 0;
    return m_counted + running;
}

void Stopwatch::refresh()
{
    const int whole = int(elapsed() / 1000);
    if (whole != m_seconds) {
        m_seconds = whole;
        Q_EMIT secondsChanged();
    }
}

void Stopwatch::start()
{
    if (m_running) {
        return;
    }
    m_since = m_clock();
    m_running = true;
    m_tick.start();
    Q_EMIT stateChanged();
    refresh();
}

void Stopwatch::pause()
{
    if (!m_running) {
        return;
    }
    m_counted = elapsed();
    m_running = false;
    m_tick.stop();
    Q_EMIT stateChanged();
    refresh();
}

void Stopwatch::toggle()
{
    if (m_running) {
        pause();
    } else {
        start();
    }
}

void Stopwatch::reset()
{
    const bool wasRunning = m_running;
    const bool hadTime = hasTime();
    m_tick.stop();
    m_running = false;
    m_counted = 0;
    m_since = 0;
    if (hadTime || wasRunning) {
        Q_EMIT stateChanged();
    }
    refresh();
}
