// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include <QHash>
#include <QObject>
#include <QProcess>
#include <QString>
#include <QVariantList>

// What used the battery today, app by app (ADR-0485). The measure is the
// processor time each app used, taken from systemd's own accounting of the
// user's apps: the apps that closed today from the journal's resource lines
// (MESSAGE_ID ae8f7b86..., CPU_USAGE_NSEC, USER_UNIT), the apps still open
// from `systemctl --user show`. Nothing is sampled in the background, so it
// costs nothing until the page is open. The screen and the graphics chip are
// not counted: no kernel interface gives them per app on every machine.
class EnergyToday : public QObject
{
    Q_OBJECT
    // False until the first answer.
    Q_PROPERTY(bool ready READ ready NOTIFY changed)
    // The busiest apps, the busiest first: maps with "name", "iconName",
    // "level" ("high", "medium", "low"), "levelText" and "share" (0 to 1,
    // of what the listed apps used together).
    Q_PROPERTY(QVariantList apps READ apps NOTIFY changed)

public:
    // An app's use: processor time in nanoseconds, by desktop entry name.
    using Usage = QHash<QString, qint64>;

    struct Entry {
        QString name;
        qint64 nanoseconds = 0;
        double share = 0;
    };

    explicit EnergyToday(QObject *parent = nullptr);

    bool ready() const;
    QVariantList apps() const;

    void refresh();

    // The desktop entry name in a unit name KIO, systemd's autostart
    // generator or Flatpak gave an app; "" for other units.
    static QString desktopNameForUnit(const QString &unit);
    // The apps that stopped: one JSON object per line from journalctl.
    static Usage parseJournal(const QByteArray &lines);
    // The apps that are open: the blocks `systemctl --user show
    // --property=Id,CPUUsageNSEC,ActiveEnterTimestampMonotonic` prints,
    // `nowMonotonic` the monotonic time in microseconds and `todayMicroseconds`
    // how long today has lasted. An app that was started before today began
    // counts for the part of its time that falls in today, assuming it worked
    // evenly.
    static Usage parseRunning(const QByteArray &blocks, qint64 nowMonotonic, qint64 todayMicroseconds);
    // The apps above the least that is worth listing, the busiest first, at
    // most `maximum`; each one's share of the listed total.
    static QList<Entry> rank(const Usage &usage, int maximum);
    // "high" from 40 % of the listed use, "medium" from 15 %, otherwise "low".
    static QString levelFor(double share);
    static QString levelText(const QString &level);

Q_SIGNALS:
    void changed();

private:
    void combine();

    bool m_ready = false;
    int m_waiting = 0;
    Usage m_stopped;
    Usage m_running;
    QVariantList m_apps;
};
