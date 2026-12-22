/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "systemstats.h"

#include <KConfigGroup>
#include <KSharedConfig>

#include <QDir>
#include <QFile>

using namespace Qt::StringLiterals;

namespace
{
QByteArray readFile(const QString &path)
{
    QFile file(path);
    return file.open(QIODevice::ReadOnly) ? file.readAll() : QByteArray();
}

QByteArray readCpuTotals(const QString &path)
{
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly | QIODevice::Unbuffered)) {
        return {};
    }

    // The aggregate CPU counters are on the first line. Avoid copying and
    // splitting per-core counters, interrupts and other unused data on the
    // GUI thread. Fall back to the full input if the first line is longer.
    QByteArray data = file.read(256);
    qsizetype end = data.indexOf('\n');
    if (end < 0 && data.size() == 256) {
        data += file.readAll();
        end = data.indexOf('\n');
    }
    if (end >= 0) {
        data.truncate(end);
    }
    return data;
}
}

SystemStats::SystemStats(QObject *parent)
    : QObject(parent)
    , m_watcher(KConfigWatcher::create(KSharedConfig::openConfig(u"@DISTRO_ID@rc"_s)))
    , m_sensor(temperatureSensor())
{
    m_timer.setInterval(2000);
    connect(&m_timer, &QTimer::timeout, this, &SystemStats::sample);
    connect(m_watcher.data(), &KConfigWatcher::configChanged, this, [this](const KConfigGroup &group) {
        if (group.name() == u"TopBar"_s) {
            readSettings();
        }
    });
    readSettings();
}

void SystemStats::readSettings()
{
    const KConfigGroup group(KSharedConfig::openConfig(u"@DISTRO_ID@rc"_s), u"TopBar"_s);
    m_showCpu = group.readEntry("ShowCpu", false);
    m_showMemory = group.readEntry("ShowMemory", false);
    m_showTemperature = group.readEntry("ShowTemperature", false) && !m_sensor.isEmpty();
    Q_EMIT settingsChanged();
    updateTimer();
}

// While the top bar shows a number or a System Monitor widget is on a
// desktop. Several widgets share the one sampler.
bool SystemStats::sampling() const
{
    return m_showCpu || m_showMemory || m_showTemperature || m_watchers > 0;
}

void SystemStats::setCovered(bool covered)
{
    if (covered == m_covered) {
        return;
    }
    m_covered = covered;
    updateTimer();
}

void SystemStats::updateTimer()
{
    if (sampling() && !m_covered) {
        if (!m_timer.isActive()) {
            sample();
            m_timer.start();
        }
    } else {
        m_timer.stop();
        m_lastTotal = m_lastIdle = 0;
    }
}

void SystemStats::setWidgetWatching(bool on)
{
    const int next = qMax(0, m_watchers + (on ? 1 : -1));
    if (next == m_watchers) {
        return;
    }
    m_watchers = next;
    updateTimer();
}

QString SystemStats::temperatureSensor()
{
    // The CPU package sensor when there is one, else the first thermal zone
    // that reads a plausible value.
    const QDir zones(u"/sys/class/thermal"_s);
    QString fallback;
    for (const QString &zone : zones.entryList({u"thermal_zone*"_s}, QDir::Dirs | QDir::NoDotAndDotDot, QDir::Name)) {
        const QString base = zones.filePath(zone);
        bool ok = false;
        const int milli = readFile(base + u"/temp"_s).trimmed().toInt(&ok);
        if (!ok || milli <= 0 || milli > 150000) {
            continue;
        }
        const QByteArray type = readFile(base + u"/type"_s).trimmed();
        if (type == "x86_pkg_temp" || type.startsWith("cpu")) {
            return base + u"/temp"_s;
        }
        if (fallback.isEmpty()) {
            fallback = base + u"/temp"_s;
        }
    }
    return fallback;
}

void SystemStats::sample()
{
    // A widget or a top-bar item shows the number; the ones nobody shows
    // are not read.
    const bool cpuOn = m_showCpu || m_watchers > 0;
    const bool memoryOn = m_showMemory || m_watchers > 0;
    const bool temperatureOn = (m_showTemperature || m_watchers > 0) && !m_sensor.isEmpty();
    if (cpuOn) {
        // First line of /proc/stat: cpu user nice system idle iowait irq softirq steal ...
        const QList<QByteArray> fields = readCpuTotals(u"/proc/stat"_s).simplified().split(' ');
        if (fields.size() > 5 && fields.at(0) == "cpu") {
            quint64 total = 0;
            for (int i = 1; i < qMin(fields.size(), 9); ++i) {
                total += fields.at(i).toULongLong();
            }
            const quint64 idle = fields.at(4).toULongLong() + fields.at(5).toULongLong();
            if (m_lastTotal > 0 && total > m_lastTotal) {
                const quint64 busy = (total - m_lastTotal) - qMin(total - m_lastTotal, idle - m_lastIdle);
                m_cpuPercent = int(100 * busy / (total - m_lastTotal));
            }
            m_lastTotal = total;
            m_lastIdle = idle;
        }
    }
    if (memoryOn) {
        quint64 total = 0;
        quint64 available = 0;
        for (const QByteArray &line : readFile(u"/proc/meminfo"_s).split('\n')) {
            if (line.startsWith("MemTotal:")) {
                total = line.simplified().split(' ').value(1).toULongLong();
            } else if (line.startsWith("MemAvailable:")) {
                available = line.simplified().split(' ').value(1).toULongLong();
            }
        }
        m_memoryPercent = total > 0 ? int(100 * (total - qMin(total, available)) / total) : -1;
    }
    if (temperatureOn) {
        bool ok = false;
        const int milli = readFile(m_sensor).trimmed().toInt(&ok);
        m_temperature = ok ? (milli + 500) / 1000 : -1;
    }
    Q_EMIT updated();
}

bool SystemStats::showCpu() const
{
    return m_showCpu;
}

bool SystemStats::showMemory() const
{
    return m_showMemory;
}

bool SystemStats::showTemperature() const
{
    return m_showTemperature;
}

int SystemStats::cpuPercent() const
{
    return m_cpuPercent;
}

int SystemStats::memoryPercent() const
{
    return m_memoryPercent;
}

int SystemStats::temperature() const
{
    return m_temperature;
}
