// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "energytoday.h"

#include <KLocalizedString>
#include <KService>

#include <QDateTime>
#include <QJsonDocument>
#include <QJsonObject>
#include <QRegularExpression>

#include <algorithm>
#include <time.h>

using namespace Qt::StringLiterals;

namespace
{
// systemd's unit name escaping: \xNN for every byte but letters, digits,
// ':', '_' and '.'.
QString unescape(const QString &text)
{
    QByteArray bytes;
    const QByteArray raw = text.toUtf8();
    for (qsizetype i = 0; i < raw.size(); ++i) {
        if (raw.at(i) == '\\' && i + 3 < raw.size() && raw.at(i + 1) == 'x') {
            bool ok = false;
            const int value = raw.mid(i + 2, 2).toInt(&ok, 16);
            if (ok) {
                bytes.append(char(value));
                i += 3;
                continue;
            }
        }
        bytes.append(raw.at(i));
    }
    return QString::fromUtf8(bytes);
}

// Under half a minute of processor time in a whole day is not worth a line.
constexpr qint64 leastNanoseconds = 30LL * 1000 * 1000 * 1000;
constexpr int maximumShown = 6;
// systemd's "no value" for a number it does not have.
constexpr quint64 unset = std::numeric_limits<quint64>::max();

qint64 monotonicNowMicroseconds()
{
    timespec now{};
    clock_gettime(CLOCK_MONOTONIC, &now);
    return qint64(now.tv_sec) * 1000000 + now.tv_nsec / 1000;
}
}

EnergyToday::EnergyToday(QObject *parent)
    : QObject(parent)
{
}

bool EnergyToday::ready() const
{
    return m_ready;
}

QVariantList EnergyToday::apps() const
{
    return m_apps;
}

QString EnergyToday::desktopNameForUnit(const QString &unit)
{
    // KIO (kio 6.13, scopedprocessrunner.cpp and systemdprocessrunner.cpp):
    // app-<escaped name>-<uuid>.scope and app-<escaped name>@<uuid>.service;
    // systemd's autostart generator: app-<name>@autostart.service; Flatpak:
    // app-flatpak-<app id>-<pid>.scope. The same rules as the shell's battery
    // menu (ADR-0302), which reads the same units.
    static const QRegularExpression scope(u"^app-(.+)-[0-9a-f]+\\.scope$"_s);
    static const QRegularExpression service(u"^app-(.+)@[^@]*\\.service$"_s);
    QRegularExpressionMatch match = scope.match(unit);
    if (!match.hasMatch()) {
        match = service.match(unit);
    }
    if (!match.hasMatch()) {
        return {};
    }
    QString name = unescape(match.captured(1));
    if (name.startsWith(u"flatpak-"_s)) {
        name = name.mid(8);
    }
    return name;
}

EnergyToday::Usage EnergyToday::parseJournal(const QByteArray &lines)
{
    Usage usage;
    const QList<QByteArray> list = lines.split('\n');
    for (const QByteArray &line : list) {
        if (line.trimmed().isEmpty()) {
            continue;
        }
        const QJsonObject object = QJsonDocument::fromJson(line).object();
        const QString name = desktopNameForUnit(object.value(u"USER_UNIT"_s).toString());
        bool ok = false;
        // journalctl writes every field as text.
        const quint64 nanoseconds = object.value(u"CPU_USAGE_NSEC"_s).toString().toULongLong(&ok);
        if (name.isEmpty() || !ok || nanoseconds == unset) {
            continue;
        }
        usage[name] += qint64(nanoseconds);
    }
    return usage;
}

EnergyToday::Usage EnergyToday::parseRunning(const QByteArray &blocks, qint64 nowMonotonic, qint64 todayMicroseconds)
{
    Usage usage;
    const QList<QByteArray> units = blocks.split('\n');
    QString id;
    QString nanoseconds;
    QString entered;
    auto flush = [&]() {
        const QString name = desktopNameForUnit(id);
        bool usedOk = false;
        bool enteredOk = false;
        const quint64 used = nanoseconds.toULongLong(&usedOk);
        const qint64 start = entered.toLongLong(&enteredOk);
        if (!name.isEmpty() && usedOk && used != unset) {
            double counted = double(used);
            const qint64 age = nowMonotonic - start;
            // Started before today began: only today's part counts.
            if (enteredOk && start > 0 && age > todayMicroseconds && age > 0) {
                counted *= double(todayMicroseconds) / double(age);
            }
            usage[name] += qint64(counted);
        }
        id.clear();
        nanoseconds.clear();
        entered.clear();
    };
    for (const QByteArray &raw : units) {
        const QString line = QString::fromUtf8(raw).trimmed();
        if (line.isEmpty()) {
            flush();
        } else if (line.startsWith(u"Id="_s)) {
            id = line.mid(3);
        } else if (line.startsWith(u"CPUUsageNSEC="_s)) {
            nanoseconds = line.mid(13);
        } else if (line.startsWith(u"ActiveEnterTimestampMonotonic="_s)) {
            entered = line.mid(30);
        }
    }
    flush();
    return usage;
}

QList<EnergyToday::Entry> EnergyToday::rank(const Usage &usage, int maximum)
{
    QList<Entry> list;
    for (auto it = usage.cbegin(); it != usage.cend(); ++it) {
        if (it.value() >= leastNanoseconds) {
            list.append({it.key(), it.value(), 0});
        }
    }
    std::sort(list.begin(), list.end(), [](const Entry &a, const Entry &b) {
        return a.nanoseconds != b.nanoseconds ? a.nanoseconds > b.nanoseconds : a.name < b.name;
    });
    if (list.size() > maximum) {
        list.resize(maximum);
    }
    qint64 total = 0;
    for (const Entry &entry : std::as_const(list)) {
        total += entry.nanoseconds;
    }
    for (Entry &entry : list) {
        entry.share = total > 0 ? double(entry.nanoseconds) / double(total) : 0;
    }
    return list;
}

QString EnergyToday::levelFor(double share)
{
    if (share >= 0.40) {
        return u"high"_s;
    }
    if (share >= 0.15) {
        return u"medium"_s;
    }
    return u"low"_s;
}

QString EnergyToday::levelText(const QString &level)
{
    if (level == u"high"_s) {
        return i18nc("@info how much energy an app used today", "A lot");
    }
    if (level == u"medium"_s) {
        return i18nc("@info how much energy an app used today", "Some");
    }
    return i18nc("@info how much energy an app used today", "A little");
}

void EnergyToday::refresh()
{
    if (m_waiting > 0) {
        return;
    }
    m_stopped.clear();
    m_running.clear();
    m_waiting = 2;
    const QDateTime now = QDateTime::currentDateTime();
    const qint64 today = QDateTime(now.date(), QTime(0, 0)).msecsTo(now) * 1000;
    const qint64 monotonic = monotonicNowMicroseconds();

    auto done = [this] {
        if (--m_waiting == 0) {
            combine();
        }
    };

    auto *journal = new QProcess(this);
    connect(journal, &QProcess::finished, this, [this, journal, done] {
        m_stopped = parseJournal(journal->readAllStandardOutput());
        journal->deleteLater();
        done();
    });
    connect(journal, &QProcess::errorOccurred, this, [journal, done](QProcess::ProcessError error) {
        if (error == QProcess::FailedToStart) {
            journal->deleteLater();
            done();
        }
    });
    journal->start(u"journalctl"_s,
                   {u"--user"_s,
                    u"--since=today"_s,
                    u"--output=json"_s,
                    u"--output-fields=USER_UNIT,CPU_USAGE_NSEC"_s,
                    u"--no-pager"_s,
                    u"MESSAGE_ID=ae8f7b866b0347b9af31fe1c80b127c0"_s});

    auto *units = new QProcess(this);
    connect(units, &QProcess::finished, this, [this, units, done, monotonic, today] {
        m_running = parseRunning(units->readAllStandardOutput(), monotonic, today);
        units->deleteLater();
        done();
    });
    connect(units, &QProcess::errorOccurred, this, [units, done](QProcess::ProcessError error) {
        if (error == QProcess::FailedToStart) {
            units->deleteLater();
            done();
        }
    });
    units->start(u"systemctl"_s,
                 {u"--user"_s,
                  u"show"_s,
                  u"--property=Id,CPUUsageNSEC,ActiveEnterTimestampMonotonic"_s,
                  u"app-*.scope"_s,
                  u"app-*.service"_s});
}

void EnergyToday::combine()
{
    Usage total = m_stopped;
    for (auto it = m_running.cbegin(); it != m_running.cend(); ++it) {
        total[it.key()] += it.value();
    }
    QVariantList apps;
    for (const Entry &entry : rank(total, maximumShown * 2)) {
        const KService::Ptr service = KService::serviceByDesktopName(entry.name);
        // Helpers and background units are not apps the person opened.
        if (!service || service->noDisplay()) {
            continue;
        }
        apps.append(QVariantMap{
            {u"name"_s, service->name()},
            {u"iconName"_s, service->icon().isEmpty() ? u"application-x-executable"_s : service->icon()},
            {u"nanoseconds"_s, entry.nanoseconds},
        });
        if (apps.size() == maximumShown) {
            break;
        }
    }
    // The shares and levels are those of the apps shown.
    double listed = 0;
    for (const QVariant &app : std::as_const(apps)) {
        listed += app.toMap().value(u"nanoseconds"_s).toDouble();
    }
    for (QVariant &app : apps) {
        QVariantMap map = app.toMap();
        const double share = listed > 0 ? map.value(u"nanoseconds"_s).toDouble() / listed : 0;
        const QString level = levelFor(share);
        map.insert(u"share"_s, share);
        map.insert(u"level"_s, level);
        map.insert(u"levelText"_s, levelText(level));
        app = map;
    }
    m_apps = apps;
    m_ready = true;
    Q_EMIT changed();
}
