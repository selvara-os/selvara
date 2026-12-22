// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "motionclock.h"

#include "spring.h"

#include <QCoreApplication>
#include <QEvent>
#include <QGuiApplication>
#include <QQuickWindow>
#include <QScreen>

#include <private/qsgrenderloop_p.h>

#include <algorithm>
#include <cmath>

double FrameGrid::tick(double interval)
{
    if (!m_wall.isValid()) {
        m_wall.start();
    }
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

FrameDriver::FrameDriver(FrameGrid *grid, QObject *parent)
    : QAnimationDriver(parent)
    , m_grid(grid)
{
    m_fallback.setTimerType(Qt::PreciseTimer);
    connect(&m_fallback, &QTimer::timeout, this, &FrameDriver::advance);
    qApp->installEventFilter(this);
    const auto windows = QGuiApplication::allWindows();
    for (QWindow *window : windows) {
        if (auto *quick = qobject_cast<QQuickWindow *>(window)) {
            connect(quick, &QQuickWindow::frameSwapped, this, &FrameDriver::frameSwapped, Qt::UniqueConnection);
        }
    }
}

bool FrameDriver::eventFilter(QObject *watched, QEvent *event)
{
    if (event->type() == QEvent::PlatformSurface || event->type() == QEvent::Expose) {
        if (auto *quick = qobject_cast<QQuickWindow *>(watched)) {
            connect(quick, &QQuickWindow::frameSwapped, this, &FrameDriver::frameSwapped, Qt::UniqueConnection);
        }
    }
    return false;
}

void FrameDriver::start()
{
    // Not through MotionClock::instance(): installing the driver while
    // animations run starts it from inside the clock's constructor.
    m_startTime = m_grid->tick(MotionClock::frameInterval());
    m_lastAdvance = -1;
    QAnimationDriver::start();
    // While no window presents frames the timer keeps time moving, a
    // little slower than the display so that frames take over when they
    // come.
    m_fallback.start(std::max(2, int(std::ceil(MotionClock::frameInterval() * 1500))));
    // The first step, so that the animated values change and a window
    // asks for its next frame.
    QMetaObject::invokeMethod(this, &FrameDriver::advance, Qt::QueuedConnection);
}

void FrameDriver::stop()
{
    m_fallback.stop();
    QAnimationDriver::stop();
}

void FrameDriver::frameSwapped()
{
    if (isRunning()) {
        advance();
    }
}

void FrameDriver::advance()
{
    if (!isRunning()) {
        return;
    }
    const double time = m_grid->tick(MotionClock::frameInterval());
    if (time <= m_lastAdvance) {
        // A second window presented in the same refresh interval.
        return;
    }
    m_lastAdvance = time;
    m_fallback.start();
    advanceAnimation();
}

qint64 FrameDriver::elapsed() const
{
    return qRound64((m_grid->time() - m_startTime) * 1000);
}

MotionClock *MotionClock::instance()
{
    static MotionClock *clock = new MotionClock;
    return clock;
}

MotionClock::MotionClock()
    : QAbstractAnimation(qApp)
{
    // The threaded render loop steps animations with the display itself;
    // every other loop needs the driver.
    const QSGRenderLoop *loop = QSGRenderLoop::instance();
    if (loop && !QByteArray(loop->metaObject()->className()).contains("Threaded") && !qEnvironmentVariableIsSet("@DISTRO_ID@_NO_FRAME_DRIVER")) {
        m_driver = new FrameDriver(&m_grid, this);
        m_driver->install();
    }
}

double MotionClock::frameInterval()
{
    qreal rate = 0;
    const auto screens = QGuiApplication::screens();
    for (const QScreen *screen : screens) {
        rate = std::max(rate, screen->refreshRate());
    }
    return 1.0 / (rate < 1 ? 60.0 : rate);
}

double MotionClock::now()
{
    if (m_stepping || (m_driver && m_driver->isRunning())) {
        return m_grid.time();
    }
    return m_grid.tick(frameInterval());
}

void MotionClock::add(Spring *spring)
{
    if (!m_springs.contains(spring)) {
        m_springs.append(spring);
    }
    if (state() != Running) {
        start();
    }
}

void MotionClock::remove(Spring *spring)
{
    m_springs.removeOne(spring);
    if (m_springs.isEmpty() && !m_stepping) {
        stop();
    }
}

void MotionClock::updateCurrentTime(int)
{
    // With the driver the grid has already moved to this frame; with Qt's
    // own driver it moves here.
    const double time = (m_driver && m_driver->isRunning()) ? m_grid.time() : m_grid.tick(frameInterval());
    m_stepping = true;
    const QList<Spring *> springs = m_springs;
    for (Spring *spring : springs) {
        if (m_springs.contains(spring)) {
            spring->step(time);
        }
    }
    m_stepping = false;
    if (m_springs.isEmpty()) {
        stop();
    }
}
