/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <KConfigWatcher>

#include <QObject>
#include <QString>
#include <QTimer>

// CPU load, memory use and temperature for the optional top bar items
// (docs/brief.md 3.4, ADR-0149). Read from /proc and /sys every two seconds, and
// only while at least one item is shown. The items are switched on in
// @DISTRO_ID@rc [TopBar] (System Settings > Top Bar), watched live.
class SystemStats : public QObject
{
    Q_OBJECT
    Q_PROPERTY(bool showCpu READ showCpu NOTIFY settingsChanged)
    Q_PROPERTY(bool showMemory READ showMemory NOTIFY settingsChanged)
    Q_PROPERTY(bool showTemperature READ showTemperature NOTIFY settingsChanged)
    // Percentages from 0 to 100, -1 when unknown.
    Q_PROPERTY(int cpuPercent READ cpuPercent NOTIFY updated)
    Q_PROPERTY(int memoryPercent READ memoryPercent NOTIFY updated)
    // Degrees Celsius, -1 when the machine reports no temperature.
    Q_PROPERTY(int temperature READ temperature NOTIFY updated)

public:
    explicit SystemStats(QObject *parent = nullptr);

    bool showCpu() const;
    bool showMemory() const;
    bool showTemperature() const;
    int cpuPercent() const;
    int memoryPercent() const;
    int temperature() const;

    // The sensor the temperature item reads, empty when there is none.
    static QString temperatureSensor();

    // A System Monitor widget is on the desktop. It samples while one is
    // there even when no top-bar item shows the numbers, and stops again
    // when the last one is gone: nothing is read while nothing shows it.
    // A counter, because several widgets can be on several screens.
    Q_INVOKABLE void setWidgetWatching(bool on);

    // A full-screen application covers everything that shows these numbers:
    // nothing is read until it goes, then they are read at once.
    Q_INVOKABLE void setCovered(bool covered);

Q_SIGNALS:
    void settingsChanged();
    void updated();

private:
    void readSettings();
    void sample();
    bool sampling() const;
    void updateTimer();

    KConfigWatcher::Ptr m_watcher;
    QTimer m_timer;
    bool m_showCpu = false;
    bool m_showMemory = false;
    bool m_showTemperature = false;
    int m_watchers = 0;
    bool m_covered = false;
    QString m_sensor;
    quint64 m_lastTotal = 0;
    quint64 m_lastIdle = 0;
    int m_cpuPercent = -1;
    int m_memoryPercent = -1;
    int m_temperature = -1;
};
