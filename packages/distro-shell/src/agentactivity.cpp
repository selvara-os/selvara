/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "agentactivity.h"

#include <KConfigGroup>

#include <QDateTime>
#include <QStandardPaths>

#include <algorithm>

using namespace Qt::StringLiterals;

namespace
{
QVariantMap mapOf(const AgentSession &session)
{
    QVariantList pids;
    for (int pid : session.pids) {
        pids << pid;
    }
    return {{u"key"_s, session.key},
            {u"provider"_s, session.provider},
            {u"name"_s, session.name},
            {u"folder"_s, session.folder},
            {u"startedAt"_s, session.startedAt},
            {u"endedAt"_s, session.endedAt},
            {u"pids"_s, pids}};
}
}

AgentActivity::Options AgentActivity::sessionOptions()
{
    return {{}, KSharedConfig::openConfig(u"@DISTRO_ID@rc"_s),
            QStandardPaths::writableLocation(QStandardPaths::CacheLocation) + u"/agent-usage"_s};
}

AgentActivity::AgentActivity(Options options, QObject *parent)
    : QObject(parent)
    , m_options(std::move(options))
    , m_configWatcher(KConfigWatcher::create(m_options.config))
    , m_usageTimer(this)
{
    qRegisterMetaType<QList<AgentSession>>();
    connect(m_configWatcher.data(), &KConfigWatcher::configChanged, this, [this](const KConfigGroup &group) {
        if (group.name() == u"Agents"_s) {
            apply();
        }
    });
    m_usageTimer.setInterval(int(std::clamp<qint64>(m_options.usageIntervalMs / 12, 50, 10000)));
    connect(&m_usageTimer, &QTimer::timeout, this, [this] {
        askUsage(m_options.usageIntervalMs);
    });
    apply();
}

AgentActivity::~AgentActivity()
{
    if (m_watcher) {
        m_watcher->deleteLater();
    }
    m_thread.quit();
    m_thread.wait();
}

bool AgentActivity::showWork() const
{
    return m_options.config->group(u"Agents"_s).readEntry("ShowWork", true);
}

bool AgentActivity::showUsage() const
{
    return showWork() && m_options.config->group(u"Agents"_s).readEntry("ShowUsage", true);
}

void AgentActivity::apply()
{
    const bool wanted = showWork();
    if (wanted && !m_watching) {
        if (!m_watcher) {
            m_watcher = new AgentWatcher(m_options.watcher);
            m_watcher->moveToThread(&m_thread);
            connect(m_watcher, &AgentWatcher::providersChanged, this, [this](const QStringList &ids) {
                m_present = ids;
                Q_EMIT usageChanged();
            });
            connect(m_watcher, &AgentWatcher::sessionsChanged, this, [this](const QList<AgentSession> &sessions) {
                m_sessions.clear();
                if (m_watching) {
                    for (const AgentSession &session : sessions) {
                        m_sessions << mapOf(session);
                    }
                }
                Q_EMIT sessionsChanged();
            });
            connect(m_watcher, &AgentWatcher::turnFinished, this, [this](const AgentSession &session) {
                if (m_watching) {
                    m_lastFinished = mapOf(session);
                    Q_EMIT finished();
                }
            });
            m_thread.start(QThread::LowPriority);
        }
        m_watching = true;
        QMetaObject::invokeMethod(m_watcher, &AgentWatcher::start, Qt::QueuedConnection);
    } else if (!wanted && m_watching) {
        m_watching = false;
        QMetaObject::invokeMethod(m_watcher, &AgentWatcher::stop, Qt::QueuedConnection);
        m_present.clear();
        m_sessions.clear();
        Q_EMIT sessionsChanged();
    }
    if (!showUsage()) {
        for (const Usage &usage : std::as_const(m_usage)) {
            delete usage.probe;
        }
        m_usage.clear();
    }
    Q_EMIT usageChanged();
    askUsage(m_options.usageIntervalMs);
}

QVariantList AgentActivity::sessions() const
{
    return m_sessions;
}

QVariantMap AgentActivity::lastFinished() const
{
    return m_lastFinished;
}

QVariantList AgentActivity::usage() const
{
    QVariantList list;
    if (!showUsage()) {
        return list;
    }
    for (const AgentProvider &provider : agentProviders(m_options.watcher.places)) {
        if (provider.usage == AgentUsageKind::NoUsage || !m_present.contains(provider.id)) {
            continue;
        }
        const Usage usage = m_usage.value(provider.id);
        const qint64 now = QDateTime::currentMSecsSinceEpoch();
        QVariantList windows;
        for (const QVariant &value : usage.windows) {
            QVariantMap window = value.toMap();
            const qint64 resetsAt = window.value(u"resetsAt"_s).toLongLong();
            // Past its reset the share used is no longer true.
            window.insert(u"expired"_s, resetsAt > 0 && resetsAt <= now);
            windows << window;
        }
        list << QVariantMap{{u"provider"_s, provider.id}, {u"name"_s, provider.name},
                            {u"state"_s, usage.state.isEmpty() ? u"asking"_s : usage.state},
                            {u"asking"_s, usage.probe && usage.probe->busy()},
                            {u"windows"_s, windows}, {u"askedAt"_s, usage.askedAt}, {u"answeredAt"_s, usage.answeredAt}};
    }
    return list;
}

void AgentActivity::setUsageShown(bool shown)
{
    m_cardShown = shown;
    followViewers();
}

void AgentActivity::setUsageViewer(QObject *viewer, bool shown)
{
    if (!viewer) {
        return;
    }
    if (shown && !m_usageViewers.contains(viewer)) {
        m_usageViewers.insert(viewer);
        connect(viewer, &QObject::destroyed, this, [this](QObject *gone) {
            m_usageViewers.remove(gone);
            followViewers();
        });
    } else if (!shown && m_usageViewers.remove(viewer)) {
        disconnect(viewer, &QObject::destroyed, this, nullptr);
    }
    followViewers();
}

void AgentActivity::followViewers()
{
    const bool shown = m_cardShown || !m_usageViewers.isEmpty();
    if (shown == m_usageShown) {
        return;
    }
    m_usageShown = shown;
    if (shown) {
        m_usageTimer.start();
        askUsage(m_options.usageStaleMs);
    } else {
        m_usageTimer.stop();
    }
}

void AgentActivity::refreshUsage()
{
    askUsage(m_options.usageStaleMs);
}

void AgentActivity::askUsage(qint64 minimumAgeMs)
{
    if (!m_usageShown || !showUsage()) {
        return;
    }
    const qint64 now = QDateTime::currentMSecsSinceEpoch();
    for (const AgentProvider &provider : agentProviders(m_options.watcher.places)) {
        if (provider.usage == AgentUsageKind::NoUsage || !m_present.contains(provider.id)) {
            continue;
        }
        Usage &usage = m_usage[provider.id];
        // A window that started again since the last question: ask now.
        const bool renewed = std::any_of(usage.windows.cbegin(), usage.windows.cend(), [&](const QVariant &value) {
            const qint64 resetsAt = value.toMap().value(u"resetsAt"_s).toLongLong();
            return resetsAt > usage.askedAt && resetsAt <= now;
        });
        if ((usage.probe && usage.probe->busy()) || (!renewed && usage.askedAt > 0 && now - usage.askedAt < minimumAgeMs)) {
            continue;
        }
        const QString program = agentExecutable(provider, m_options.watcher.places);
        if (program.isEmpty()) {
            continue;
        }
        if (!usage.probe) {
            usage.probe = new AgentUsageProbe(this);
            connect(usage.probe, &AgentUsageProbe::answered, this, [this, id = provider.id](const AgentUsageAnswer &answer) {
                Usage &of = m_usage[id];
                of.state = answer.state == AgentUsageAnswer::Ready ? u"ready"_s
                    : answer.state == AgentUsageAnswer::NoLimits ? u"none"_s : u"failed"_s;
                // A question that failed leaves the figures it had, with
                // their age.
                if (answer.state != AgentUsageAnswer::Failed) {
                    of.windows = answer.windows;
                    of.answeredAt = QDateTime::currentMSecsSinceEpoch();
                }
                Q_EMIT usageChanged();
            });
        }
        usage.askedAt = now;
        usage.probe->ask(provider.usage, program, m_options.watcher.places.environment, m_options.usageDirectory);
        Q_EMIT usageChanged();
    }
}
