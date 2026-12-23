/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <QElapsedTimer>
#include <QFileSystemWatcher>
#include <QList>
#include <QObject>
#include <QString>
#include <QTimer>
#include <QUrl>

#include <functional>

// One download of a browser. It has the properties that the Activity Pill
// reads from a transfer of the job tracker, so that both are shown the same
// way. Browsers do not say how large the file will be: percent is -1.
class WebDownload : public QObject
{
    Q_OBJECT
    Q_PROPERTY(int serial MEMBER serial NOTIFY serialChanged)
    Q_PROPERTY(int percent READ percent CONSTANT)
    Q_PROPERTY(int lastPercent READ lastPercent NOTIFY changed)
    Q_PROPERTY(bool paused READ paused NOTIFY changed)
    Q_PROPERTY(QString title MEMBER title CONSTANT)
    Q_PROPERTY(QString lastTitle MEMBER title CONSTANT)
    Q_PROPERTY(QString statusText READ statusText NOTIFY changed)
    Q_PROPERTY(QString glyph READ glyph CONSTANT)
    Q_PROPERTY(QUrl target READ target CONSTANT)
    Q_PROPERTY(QObject *jobDetails READ jobDetails CONSTANT)
    Q_PROPERTY(qint64 processedBytes MEMBER bytes NOTIFY changed)
    Q_PROPERTY(qint64 totalBytes READ totalBytes CONSTANT)
    Q_PROPERTY(qint64 speed MEMBER speed NOTIFY changed)
    Q_PROPERTY(bool suspendable READ no CONSTANT)
    Q_PROPERTY(bool killable READ no CONSTANT)

public:
    using QObject::QObject;

    int percent() const { return -1; }
    int lastPercent() const { return finished ? 100 : -1; }
    bool paused() const { return stalled; }
    QString statusText() const;
    QString glyph() const { return QStringLiteral("folder-download-symbolic"); }
    QUrl target() const { return QUrl::fromLocalFile(partPath); }
    QObject *jobDetails() { return this; }
    qint64 totalBytes() const { return 0; }
    bool no() const { return false; }

    int serial = 0;
    QString title;
    QString partPath;
    QString finalPath;
    qint64 bytes = 0;
    qint64 speed = 0;
    qint64 grownAt = 0;
    qint64 readAt = 0;
    bool shown = false;
    bool stalled = false;
    bool finished = false;

Q_SIGNALS:
    void serialChanged();
    void changed();
};

// The downloads of web browsers, which report them to nobody: read from the
// unfinished files they keep in the Downloads folder (ADR-0986).
// - Firefox and LibreWolf reserve "file.iso", empty, and write
//   "file.<8 characters>.iso.part" next to it. A ".part" without its empty
//   file belongs to something else, such as a copy made by Files.
// - Chromium and its relatives write "file.iso.crdownload".
// Only names and sizes are read, on another thread, and only while an
// unfinished file is there. One left behind by a crash never grows, and is
// not shown.
class WebDownloads : public QObject
{
    Q_OBJECT
    Q_PROPERTY(QList<QObject *> downloads READ downloads NOTIFY downloadsChanged)

public:
    struct Partial {
        QString partPath;
        QString finalPath;
        QString title;
        qint64 bytes = 0;
    };

    explicit WebDownloads(const QString &folder, QObject *parent = nullptr);

    // Those that are running or waiting, the oldest first.
    QList<QObject *> downloads() const;

    // The unfinished downloads in a folder.
    static QList<Partial> scan(const QString &folder);

    // What a scan found, at a time in milliseconds; finalSize says how large
    // a finished file is, -1 when it is not there.
    void apply(const QList<Partial> &found, qint64 now, const std::function<qint64(const QString &)> &finalSize);

    static constexpr qint64 StalledAfter = 10'000;
    static constexpr qint64 ForgottenAfter = 300'000;

Q_SIGNALS:
    void downloadsChanged();

private:
    void read();
    void watchIdle();

    QString m_folder;
    QFileSystemWatcher m_watcher;
    QTimer m_timer;
    QElapsedTimer m_clock;
    QList<WebDownload *> m_items;
    bool m_reading = false;
    bool m_again = false;
};
