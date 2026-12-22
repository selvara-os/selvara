/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <QObject>
#include <QString>
#include <QTimer>

#include <functional>

// The stopwatch shared by the Activity Island and the taskbar's live
// activity: it counts the time it runs from the clock, keeps what it
// counted when paused, and ticks only while it runs (a few times a second,
// and the signal comes only when the whole seconds change).
class Stopwatch : public QObject
{
    Q_OBJECT
    // Counting now.
    Q_PROPERTY(bool running READ running NOTIFY stateChanged)
    // Running or paused with time on it: the taskbar shows it as an activity.
    Q_PROPERTY(bool hasTime READ hasTime NOTIFY stateChanged)
    // Whole seconds counted.
    Q_PROPERTY(int seconds READ seconds NOTIFY secondsChanged)
    // The same time as mm:ss (minutes are not capped at 59).
    Q_PROPERTY(QString text READ text NOTIFY secondsChanged)

public:
    using Clock = std::function<qint64()>;

    // clock: milliseconds of wall time (the tests give their own).
    explicit Stopwatch(QObject *parent = nullptr, Clock clock = {});

    bool running() const;
    bool hasTime() const;
    int seconds() const;
    QString text() const;

    // The text for a number of whole seconds.
    static QString clockText(int seconds);

    Q_INVOKABLE void start();
    Q_INVOKABLE void pause();
    Q_INVOKABLE void toggle();
    // Stops it and puts it back to zero.
    Q_INVOKABLE void reset();

Q_SIGNALS:
    void stateChanged();
    void secondsChanged();

public Q_SLOTS:
    // Reads the clock again; the tick calls it while the stopwatch runs.
    void refresh();

private:
    qint64 elapsed() const;

    Clock m_clock;
    QTimer m_tick;
    bool m_running = false;
    // Milliseconds counted before the current run, and the clock reading
    // when the current run started.
    qint64 m_counted = 0;
    qint64 m_since = 0;
    int m_seconds = 0;
};
