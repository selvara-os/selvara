// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include <QAbstractAnimation>
#include <QAnimationDriver>
#include <QElapsedTimer>
#include <QList>
#include <QObject>
#include <QTimer>

class Spring;

// The time of the frame being prepared, on the display's frame grid: the
// wall clock rounded to whole refresh intervals, so every frame moves an
// animation by the same amount whatever the jitter of the moment the
// frame was prepared at. A long gap (nothing animating) starts a new grid.
class FrameGrid
{
public:
    // Seconds since the grid's origin; the same value until a new frame's
    // tick. interval is the refresh interval in seconds.
    double tick(double interval);
    double time() const
    {
        return m_time;
    }

private:
    QElapsedTimer m_wall;
    double m_anchorWall = 0;
    double m_anchorTime = 0;
    double m_lastWall = 0;
    double m_time = 0;
};

// Advances every animation of the process once per displayed frame.
//
// Qt Quick's basic render loop, the one Qt 6.8 uses on NVIDIA under
// Wayland because its threaded loop hangs there when a window is resized
// (QTBUG-95817, ADR-0343), installs no animation driver, so animations
// advance on a 16 ms timer: 62 steps a second on any display. This driver
// steps them when a window has presented a frame, which the compositor
// paces with its frame callbacks, and falls back to a timer while no
// window is drawing.
class FrameDriver : public QAnimationDriver
{
    Q_OBJECT

public:
    explicit FrameDriver(FrameGrid *grid, QObject *parent = nullptr);

    void advance() override;
    qint64 elapsed() const override;
    bool eventFilter(QObject *watched, QEvent *event) override;

protected:
    void start() override;
    void stop() override;

private:
    void frameSwapped();

    FrameGrid *const m_grid;
    QTimer m_fallback;
    double m_startTime = 0;
    double m_lastAdvance = -1;
};

// Steps the springs of the process, once per frame, with the frame's time.
class MotionClock : public QAbstractAnimation
{
    Q_OBJECT

public:
    static MotionClock *instance();

    // The time of the current frame, in seconds.
    double now();
    // The refresh interval of the fastest screen, in seconds.
    static double frameInterval();
    bool ownsDriver() const
    {
        return m_driver != nullptr;
    }

    void add(Spring *spring);
    void remove(Spring *spring);

    int duration() const override
    {
        return -1;
    }

protected:
    void updateCurrentTime(int currentTime) override;

private:
    MotionClock();

    FrameGrid m_grid;
    FrameDriver *m_driver = nullptr;
    QList<Spring *> m_springs;
    bool m_stepping = false;
};
