/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include "agentusage.h"
#include "agentwatcher.h"

#include <KConfigWatcher>
#include <KSharedConfig>

#include <QHash>
#include <QSet>
#include <QThread>
#include <QVariantList>

// The coding agents as the taskbar shows them: the turns running now, the
// last one that finished, and the usage limits while their card shows. Both
// are on by default (@DISTRO_ID@rc [Agents] ShowWork and ShowUsage) and do
// nothing where no agent is installed.
class AgentActivity : public QObject
{
    Q_OBJECT
    // Each: "key", "provider", "name", "folder", "startedAt" (ms since the
    // epoch), "pids". The oldest first.
    Q_PROPERTY(QVariantList sessions READ sessions NOTIFY sessionsChanged)
    // The turn that finished last, with "endedAt" as well.
    Q_PROPERTY(QVariantMap lastFinished READ lastFinished NOTIFY finished)
    // One entry for each agent installed that can tell its limits: "name",
    // "state" ("asking" before the first answer, "ready", "none" or
    // "failed"), "asking" (a question is out), "windows" (kept when a later
    // question fails; "expired" once past its reset), "askedAt" and
    // "answeredAt" (when the windows shown were read, 0 for never).
    Q_PROPERTY(QVariantList usage READ usage NOTIFY usageChanged)

public:
    struct Options {
        AgentWatcher::Options watcher;
        KSharedConfig::Ptr config;
        QString usageDirectory;
        // While shown the limits are asked for again this often, and a card
        // that opens asks at once for figures older than usageStaleMs.
        qint64 usageIntervalMs = 2 * 60 * 1000;
        qint64 usageStaleMs = 60 * 1000;
    };

    static Options sessionOptions();
    explicit AgentActivity(Options options, QObject *parent = nullptr);
    ~AgentActivity() override;

    QVariantList sessions() const;
    QVariantMap lastFinished() const;
    QVariantList usage() const;

    // The card with the limits shows: only while it or a widget shows are
    // they asked for.
    Q_INVOKABLE void setUsageShown(bool shown);
    // The same for a viewer of its own beside the card (a taskbar widget on
    // a screen); one that is destroyed stops counting.
    Q_INVOKABLE void setUsageViewer(QObject *viewer, bool shown);
    // A card opened: asks again for figures older than usageStaleMs.
    Q_INVOKABLE void refreshUsage();

Q_SIGNALS:
    void sessionsChanged();
    void finished();
    void usageChanged();

private:
    struct Usage {
        QString state;
        QVariantList windows;
        qint64 askedAt = 0;
        qint64 answeredAt = 0;
        AgentUsageProbe *probe = nullptr;
    };

    void apply();
    // Asks each agent whose last question is at least minimumAgeMs old, or
    // that has a window which started again since.
    void askUsage(qint64 minimumAgeMs);
    bool showWork() const;
    bool showUsage() const;

    Options m_options;
    KConfigWatcher::Ptr m_configWatcher;
    QThread m_thread;
    AgentWatcher *m_watcher = nullptr;
    bool m_watching = false;
    QStringList m_present;
    QVariantList m_sessions;
    QVariantMap m_lastFinished;
    QHash<QString, Usage> m_usage;
    bool m_usageShown = false;
    bool m_cardShown = false;
    QSet<QObject *> m_usageViewers;
    void followViewers();
    QTimer m_usageTimer;
};
