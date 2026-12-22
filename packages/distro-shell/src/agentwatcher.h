/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include "agentprovider.h"

#include <QHash>
#include <QMetaType>
#include <QObject>
#include <QTimer>

class QSocketNotifier;

// One turn of an agent, as the taskbar shows it.
struct AgentSession {
    QString key;
    QString provider;
    QString name;
    QString folder;
    qint64 startedAt = 0;
    qint64 endedAt = 0;
    // The processes of the session, the agent's first and then its parents:
    // one of them owns the window to bring forward.
    QList<int> pids;
};
Q_DECLARE_METATYPE(AgentSession)

// Follows the session logs of the agents that are installed, with inotify.
// It lives on a thread of its own (AgentActivity): nothing here runs on the
// shell's main thread. With no agent installed it opens nothing and starts no
// timer. Nothing is ever written next to the logs.
class AgentWatcher : public QObject
{
    Q_OBJECT

public:
    struct Options {
        AgentPlaces places = AgentPlaces::system();
        QString processDirectory = QStringLiteral("/proc");
        // A log not written for longer than this is not read at the start.
        qint64 recentMs = 2 * 60 * 60 * 1000;
        // With processes of the agent running, none in the session's folder:
        // silent for this long, the turn is over (longer while a tool runs).
        qint64 quietMs = 15 * 60 * 1000;
        qint64 quietToolMs = 2 * 60 * 60 * 1000;
        int livenessIntervalMs = 5000;
    };

    explicit AgentWatcher(Options options, QObject *parent = nullptr);
    ~AgentWatcher() override;

    // For the tests.
    int watchCount() const;
    bool polling() const;
    QStringList presentProviders() const;

public Q_SLOTS:
    // Looks for the agents again and starts watching those that are there.
    void start();
    void stop();
    // Reads what changed now, and checks that the open turns still have a
    // process.
    void flush();
    void checkProcesses();

Q_SIGNALS:
    void providersChanged(const QStringList &ids);
    // The turns running now, the oldest first.
    void sessionsChanged(const QList<AgentSession> &sessions);
    void turnFinished(const AgentSession &session);

private:
    struct Log {
        int provider = -1;
        qint64 offset = 0;
        QByteArray rest;
        // The rest of a line too long to keep is being skipped.
        bool skipping = false;
        quint32 seenClosed = 0;
        AgentTurn turn;
        QList<int> pids;
    };

    struct Process {
        int pid = 0;
        int parent = 0;
        QString cwd;
    };

    void watchTree(int provider, const QString &folder, int depth, bool existing);
    void readEvents();
    void readLog(const QString &path, bool initial);
    void readDatabase(int provider, bool initial);
    void settle(Log &log, bool initial);
    QList<Process> processesOf(const AgentProvider &provider) const;
    QList<int> parentsOf(int pid) const;
    AgentSession describe(const QString &key, const Log &log) const;
    void publish();

    Options m_options;
    QList<AgentProvider> m_providers;
    QStringList m_present;
    int m_inotify = -1;
    QSocketNotifier *m_notifier = nullptr;
    struct Watch {
        int provider = -1;
        QString folder;
        int depth = 0;
    };
    QHash<int, Watch> m_watches;
    QHash<QString, Log> m_logs;
    QSet<QString> m_dirty;
    QSet<int> m_dirtyDatabases;
    QTimer m_settle;
    QTimer m_liveness;
    QList<AgentSession> m_published;
};
