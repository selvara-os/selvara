/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include "agentprovider.h"

#include <QObject>
#include <QProcess>
#include <QTimer>
#include <QVariantList>

// The usage limits of an agent, asked of the person's own command, which
// contacts its service with the account it is signed in with. This code never
// reads a credential and never makes a connection of its own. Nothing here
// sends a prompt, so no usage is spent.

struct AgentUsageAnswer {
    enum State {
        Ready,
        // The account has no limits to show: an access key, or not signed in.
        NoLimits,
        Failed,
    };
    State state = Failed;
    // Each: "minutes" (length of the window), "model" (empty, or the name the
    // limit is for), "used" (0 to 100), "resetsAt" (ms since the epoch, 0
    // when not said).
    QVariantList windows;
};

// True when line is the awaited answer, which is then filled in.
bool parseClaudeUsage(const QByteArray &line, AgentUsageAnswer &answer);
bool parseCodexUsage(const QByteArray &line, AgentUsageAnswer &answer);
// The environment of the command: without what an enclosing session or
// another account would add to it.
QProcessEnvironment agentUsageEnvironment(const QProcessEnvironment &base);

class AgentUsageProbe : public QObject
{
    Q_OBJECT

public:
    explicit AgentUsageProbe(QObject *parent = nullptr);
    ~AgentUsageProbe() override;

    // directory: an empty folder of ours the command runs in, so that it
    // reads no project's settings.
    void ask(AgentUsageKind kind, const QString &program, const QProcessEnvironment &environment, const QString &directory);
    bool busy() const;

Q_SIGNALS:
    void answered(const AgentUsageAnswer &answer);

private:
    void send(const QByteArray &message);
    void read();
    void finish(const AgentUsageAnswer &answer);

    QProcess *m_process = nullptr;
    AgentUsageKind m_kind = AgentUsageKind::NoUsage;
    QByteArray m_buffer;
    QTimer m_timeout;
};
