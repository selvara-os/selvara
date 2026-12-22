/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <QObject>
#include <QTimer>
#include <QVariantList>

#include <functional>

// The Activity Island's timer (ADR-0492 point 3, ADR-0498): counts down to
// a moment on the clock, so a late tick or a suspended computer never makes
// it run long, and says it is over with a notification. It ticks once a
// second only while it runs.
class IslandTimer : public QObject
{
    Q_OBJECT
    Q_PROPERTY(bool running READ running NOTIFY runningChanged)
    // Seconds left, rounded up; 0 when not running.
    Q_PROPERTY(int remaining READ remaining NOTIFY remainingChanged)
    // The length it was started with, in seconds.
    Q_PROPERTY(int total READ total NOTIFY runningChanged)
    // Held where it was (the taskbar's timer controls); still running in
    // the sense that it has time left.
    Q_PROPERTY(bool paused READ paused NOTIFY pausedChanged)
    // The lengths in minutes the timer starts with, the same on the Island
    // and in the taskbar's popover.
    Q_PROPERTY(QVariantList presets READ presets CONSTANT)

public:
    using Clock = std::function<qint64()>;
    using Notifier = std::function<void(const QString &title, const QString &body)>;

    // clock: milliseconds of wall time (tests give their own);
    // notifier: shows the end (the notification server by default).
    explicit IslandTimer(QObject *parent = nullptr, Clock clock = {}, Notifier notifier = {});

    bool running() const;
    int remaining() const;
    int total() const;
    bool paused() const;
    QVariantList presets() const;

    Q_INVOKABLE void start(int seconds);
    Q_INVOKABLE void stop();
    // Holds the time left, and goes on from it.
    Q_INVOKABLE void pause();
    Q_INVOKABLE void resume();
    // Adds time to a running or paused timer (and to its length).
    Q_INVOKABLE void addTime(int seconds);
    // Shows a notification the way the timer's end does. It does not change
    // the timer; the desktop Timer widget uses it at the end of a Focus phase.
    Q_INVOKABLE void announce(const QString &title, const QString &body);

    // The notification's text for a timer of this length.
    static QString endTitle();
    static QString endBody(int seconds);

Q_SIGNALS:
    void runningChanged();
    void pausedChanged();
    void remainingChanged();
    // The time is up (not sent when stopped).
    void finished();

public Q_SLOTS:
    // Reads the clock again; the tick and the end call it.
    void update();

private:
    void schedule();

    Clock m_clock;
    Notifier m_notifier;
    QTimer m_tick;
    qint64 m_end = 0;
    int m_total = 0;
    int m_remaining = 0;
    bool m_paused = false;
    // While paused: the milliseconds that were left.
    qint64 m_pausedLeft = 0;
};
