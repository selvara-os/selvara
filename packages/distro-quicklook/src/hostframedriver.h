// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include <QAnimationDriver>
#include <QElapsedTimer>
#include <QPointer>
#include <QTimer>
#include <QWindow>

/**
 * Steps every animation of the program once per frame of a window of the
 * program, while a Quick Look inside that window is open.
 *
 * Quick Look in the window of Files is a QQuickWidget. A QQuickWidget has no
 * frames of its own: Qt then advances its animations on a 16 ms timer, which
 * is 62 steps a second on any display, so on a 180 Hz screen the panel moved
 * at 60 Hz. This driver ties the steps to the frames the compositor asks for
 * (the frame callbacks of the host window, which Qt delivers as update
 * requests): the panel is advanced, drawn and shown once per refresh.
 *
 * A step is taken when the host window's frame callback arrives after the
 * view has been drawn; a timer steps on when no frame comes (nothing was
 * drawn, the window is hidden).
 */
class HostFrameDriver : public QAnimationDriver
{
    Q_OBJECT

public:
    // host is the window whose frames pace the steps.
    explicit HostFrameDriver(QWindow *host, QObject *parent = nullptr);
    ~HostFrameDriver() override;

    // The view has been drawn: ask the host window for its next frame.
    // Called on the main thread after the view's picture is in the window.
    void viewDrawn();

    // The refresh interval used for the grid, in seconds.
    static double frameInterval();

    void advance() override;
    qint64 elapsed() const override;
    bool eventFilter(QObject *watched, QEvent *event) override;

    // Steps taken, for the tests.
    int steps() const
    {
        return m_steps;
    }

protected:
    void start() override;
    void stop() override;

private:
    // The time of this step, in seconds, on the display's grid: the wall
    // clock rounded to whole refresh intervals, so each step moves an
    // animation by the same amount whatever the jitter of the callback.
    double gridTime();
    void step();

    QPointer<QWindow> m_host;
    QTimer m_fallback;
    QElapsedTimer m_wall;
    double m_anchorWall = 0;
    double m_anchorTime = 0;
    double m_lastWall = 0;
    double m_time = 0;
    double m_startTime = 0;
    double m_lastStep = -1;
    bool m_waiting = false;
    int m_steps = 0;
};
