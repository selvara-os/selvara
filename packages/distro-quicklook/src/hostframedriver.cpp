// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "hostframedriver.h"

#include <QEvent>
#include <QGuiApplication>
#include <QMetaObject>
#include <QScreen>

#include <algorithm>
#include <cmath>

HostFrameDriver::HostFrameDriver(QWindow *host, QObject *parent)
    : QAnimationDriver(parent)
    , m_host(host)
{
    m_fallback.setTimerType(Qt::PreciseTimer);
    connect(&m_fallback, &QTimer::timeout, this, &HostFrameDriver::advance);
}

HostFrameDriver::~HostFrameDriver()
{
    if (m_host) {
        m_host->removeEventFilter(this);
    }
}

double HostFrameDriver::frameInterval()
{
    qreal rate = 0;
    const auto screens = QGuiApplication::screens();
    for (const QScreen *screen : screens) {
        rate = std::max(rate, screen->refreshRate());
    }
    return 1.0 / (rate < 1 ? 60.0 : rate);
}

double HostFrameDriver::gridTime()
{
    if (!m_wall.isValid()) {
        m_wall.start();
    }
    const double interval = frameInterval();
    const double wall = m_wall.nsecsElapsed() / 1e9;
    if (m_lastWall == 0 || wall - m_lastWall > 4 * interval) {
        // Nothing was animating: a new grid, phased on this frame.
        m_anchorWall = wall;
        m_anchorTime = std::max(m_time + interval, wall);
        m_time = m_anchorTime;
    } else {
        const double steps = std::round((wall - m_anchorWall) / interval);
        m_time = std::max(m_time, m_anchorTime + steps * interval);
    }
    m_lastWall = wall;
    return m_time;
}

void HostFrameDriver::start()
{
    m_startTime = gridTime();
    m_lastStep = -1;
    m_waiting = false;
    QAnimationDriver::start();
    if (m_host) {
        m_host->installEventFilter(this);
    }
    // While no frame comes the timer keeps time moving, a little slower than
    // the display, so that the frames take over as soon as they arrive.
    m_fallback.start(std::max(4, int(std::ceil(frameInterval() * 1500))));
    // The first step: the animated values change, the view draws and asks
    // for its next frame.
    QMetaObject::invokeMethod(this, &HostFrameDriver::advance, Qt::QueuedConnection);
}

void HostFrameDriver::stop()
{
    m_fallback.stop();
    m_waiting = false;
    QAnimationDriver::stop();
}

void HostFrameDriver::viewDrawn()
{
    if (!isRunning() || !m_host) {
        return;
    }
    // The picture of the view is in the host window and committed (this runs
    // after the draw that contained it): the window's next frame callback
    // is the next refresh, and Qt delivers it as an update request.
    m_waiting = true;
    m_host->requestUpdate();
}

bool HostFrameDriver::eventFilter(QObject *watched, QEvent *event)
{
    if (watched == m_host && event->type() == QEvent::UpdateRequest && m_waiting) {
        m_waiting = false;
        advance();
    }
    return false;
}

void HostFrameDriver::advance()
{
    if (!isRunning()) {
        return;
    }
    const double time = gridTime();
    if (time <= m_lastStep) {
        // A second trigger in the same refresh interval.
        return;
    }
    m_lastStep = time;
    ++m_steps;
    m_fallback.start();
    advanceAnimation();
}

qint64 HostFrameDriver::elapsed() const
{
    return qRound64((m_time - m_startTime) * 1000);
}
