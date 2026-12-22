/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <QByteArray>
#include <QList>
#include <QProcessEnvironment>
#include <QSet>
#include <QString>
#include <QStringList>

#include <memory>

// The coding agents the taskbar can follow (docs/design/taskbar-widgets.md,
// "AI at work"). Each provider says where its command and its session logs
// are, and reads from them only the metadata that tells whether a turn is
// running. No message text and no credential is ever kept, shown or logged.

// What is known of one session of an agent.
struct AgentTurn {
    enum Outcome {
        None,
        Finished,
        Interrupted,
        Failed,
        // Closed without anything to say about it: a local command, a
        // process that went away.
        Dropped,
    };

    QString sessionId;
    QString cwd;
    bool open = false;
    // Milliseconds since the epoch.
    qint64 startedAt = 0;
    qint64 endedAt = 0;
    qint64 lastActivity = 0;
    Outcome outcome = None;
    // Counts the turns that ended, so that one that opened and closed within
    // a single read is still seen.
    quint32 closed = 0;
    // Tools asked for and not answered yet, by their identifier.
    QSet<QString> tools;
    // A session the agent started for itself (a subagent, a review).
    bool ignored = false;
    // What a parser needs to remember between lines.
    bool continues = false;

    void openAt(qint64 time);
    void close(qint64 time, Outcome how);
};

// Reads one line of a session log into the turn. fallbackTime is used where
// a line carries no time of its own.
using AgentLineParser = void (*)(const QByteArray &line, AgentTurn &turn, qint64 fallbackTime);

void parseClaudeLine(const QByteArray &line, AgentTurn &turn, qint64 fallbackTime);
void parseCodexLine(const QByteArray &line, AgentTurn &turn, qint64 fallbackTime);
void parseCopilotLine(const QByteArray &line, AgentTurn &turn, qint64 fallbackTime);

// The sessions in OpenCode's database, from the newest messages only. Only
// the role, the times, the finish reason, whether there is an error and the
// session's folder are selected. False when the database cannot be read or
// has a layout this code does not know.
bool readOpenCodeDatabase(const QString &path, QList<AgentTurn> &sessions, qint64 now);

// Where to look and for what. The tests give an environment and a home of
// their own.
struct AgentPlaces {
    QString home;
    QProcessEnvironment environment;
    QString bundledCodex;

    static AgentPlaces system();
};

enum class AgentSource {
    // Files of one JSON object per line, in a tree under the roots.
    JsonLines,
    // One SQLite database in the root.
    OpenCodeDatabase,
};

enum class AgentUsageKind {
    NoUsage,
    // The person's claude command in print mode (get_usage).
    Claude,
    // The person's codex command as an app server (account/rateLimits/read).
    Codex,
};

struct AgentProvider {
    QString id;
    // The product's name, not translated.
    QString name;
    AgentSource source = AgentSource::JsonLines;
    AgentUsageKind usage = AgentUsageKind::NoUsage;
    AgentLineParser parser = nullptr;
    // How many folders lie between a root and the log files.
    int depth = 0;
    // Names of the command, also those of its running processes.
    QStringList commands;
    // The folders of the logs.
    QStringList roots;

    // Whether a file in a root is a session log.
    bool isLog(const QString &fileName) const;
    // The session a log belongs to, before any line names it.
    QString sessionFromPath(const QString &path) const;
};

QList<AgentProvider> agentProviders(const AgentPlaces &places);
// The command of a provider, empty when it is not installed.
QString agentExecutable(const AgentProvider &provider, const AgentPlaces &places);
// Installed and with logs: only then is anything watched or asked.
bool agentPresent(const AgentProvider &provider, const AgentPlaces &places);
