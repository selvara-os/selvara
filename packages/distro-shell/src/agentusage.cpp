/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "agentusage.h"

#include <QDateTime>
#include <QDir>
#include <QJsonDocument>
#include <QJsonObject>

#include <algorithm>

using namespace Qt::StringLiterals;

namespace
{
QVariantMap window(int minutes, const QString &model, double used, qint64 resetsAt)
{
    return {{u"minutes"_s, minutes}, {u"model"_s, model}, {u"used"_s, std::clamp(used, 0.0, 100.0)}, {u"resetsAt"_s, resetsAt}};
}
}

// Claude Code 2.1.330, control request "get_usage".
bool parseClaudeUsage(const QByteArray &line, AgentUsageAnswer &answer)
{
    const QJsonObject message = QJsonDocument::fromJson(line).object();
    const QJsonObject response = message[u"response"_s].toObject();
    if (message[u"type"_s].toString() != u"control_response"_s || response[u"request_id"_s].toString() != u"usage"_s) {
        return false;
    }
    answer = {};
    if (response[u"subtype"_s].toString() != u"success"_s) {
        return true;
    }
    const QJsonObject body = response[u"response"_s].toObject();
    const QJsonObject limits = body[u"rate_limits"_s].toObject();
    if (body[u"rate_limits_available"_s].toBool()) {
        const struct {
            QString key;
            int minutes;
            QString model;
        } known[] = {{u"five_hour"_s, 300, {}}, {u"seven_day"_s, 10080, {}}, {u"seven_day_opus"_s, 10080, u"Opus"_s},
                     {u"seven_day_sonnet"_s, 10080, u"Sonnet"_s}};
        for (const auto &one : known) {
            const QJsonObject value = limits[one.key].toObject();
            if (!value[u"utilization"_s].isDouble()) {
                continue;
            }
            const QDateTime resets = QDateTime::fromString(value[u"resets_at"_s].toString(), Qt::ISODateWithMs);
            answer.windows << window(one.minutes, one.model, value[u"utilization"_s].toDouble(), resets.isValid() ? resets.toMSecsSinceEpoch() : 0);
        }
    }
    answer.state = answer.windows.isEmpty() ? AgentUsageAnswer::NoLimits : AgentUsageAnswer::Ready;
    return true;
}

// Codex app server, method "account/rateLimits/read" (request 2).
bool parseCodexUsage(const QByteArray &line, AgentUsageAnswer &answer)
{
    const QJsonObject message = QJsonDocument::fromJson(line).object();
    if (message[u"id"_s].toInt() != 2 || (!message.contains(u"result"_s) && !message.contains(u"error"_s))) {
        return false;
    }
    answer = {};
    if (!message.contains(u"result"_s)) {
        return true;
    }
    const QJsonObject result = message[u"result"_s].toObject();
    QJsonObject limits = result[u"rateLimitsByLimitId"_s][u"codex"_s].toObject();
    if (limits.isEmpty()) {
        limits = result[u"rateLimits"_s].toObject();
    }
    for (const QString &key : {u"primary"_s, u"secondary"_s}) {
        const QJsonObject value = limits[key].toObject();
        if (value[u"usedPercent"_s].isDouble()) {
            answer.windows << window(value[u"windowDurationMins"_s].toInt(), {}, value[u"usedPercent"_s].toDouble(),
                                     static_cast<qint64>(value[u"resetsAt"_s].toDouble() * 1000));
        }
    }
    answer.state = answer.windows.isEmpty() ? AgentUsageAnswer::NoLimits : AgentUsageAnswer::Ready;
    return true;
}

QProcessEnvironment agentUsageEnvironment(const QProcessEnvironment &base)
{
    QProcessEnvironment environment = base;
    for (const QString &name : base.keys()) {
        const bool inherited = name == u"CLAUDECODE"_s || name.startsWith(u"CLAUDE_"_s) || name.startsWith(u"ANTHROPIC_"_s);
        if (inherited && name != u"CLAUDE_CONFIG_DIR"_s) {
            environment.remove(name);
        }
    }
    environment.insert(u"DISABLE_AUTOUPDATER"_s, u"1"_s);
    environment.insert(u"DISABLE_TELEMETRY"_s, u"1"_s);
    environment.insert(u"DISABLE_ERROR_REPORTING"_s, u"1"_s);
    return environment;
}

AgentUsageProbe::AgentUsageProbe(QObject *parent)
    : QObject(parent)
    , m_timeout(this)
{
    m_timeout.setSingleShot(true);
    m_timeout.setInterval(40000);
    connect(&m_timeout, &QTimer::timeout, this, [this] {
        finish({});
    });
}

AgentUsageProbe::~AgentUsageProbe()
{
    if (m_process) {
        m_process->disconnect(this);
        m_process->kill();
        m_process->waitForFinished(500);
    }
}

bool AgentUsageProbe::busy() const
{
    return m_process != nullptr;
}

void AgentUsageProbe::ask(AgentUsageKind kind, const QString &program, const QProcessEnvironment &environment, const QString &directory)
{
    if (busy() || kind == AgentUsageKind::NoUsage) {
        return;
    }
    QDir().mkpath(directory);
    m_kind = kind;
    m_buffer.clear();
    m_process = new QProcess(this);
    m_process->setProcessEnvironment(agentUsageEnvironment(environment));
    m_process->setWorkingDirectory(directory);
    // What the command says besides its answer is not read.
    m_process->setStandardErrorFile(QProcess::nullDevice());
    connect(m_process, &QProcess::readyReadStandardOutput, this, &AgentUsageProbe::read);
    connect(m_process, &QProcess::errorOccurred, this, [this](QProcess::ProcessError error) {
        if (error == QProcess::FailedToStart) {
            finish({});
        }
    });
    connect(m_process, &QProcess::finished, this, [this] {
        read();
        finish({});
    });
    connect(m_process, &QProcess::started, this, [this] {
        if (m_kind == AgentUsageKind::Claude) {
            send(R"({"type":"control_request","request_id":"initialize","request":{"subtype":"initialize"}})");
            send(R"({"type":"control_request","request_id":"usage","request":{"subtype":"get_usage","skip_behaviors":true}})");
        } else {
            send(R"({"id":1,"method":"initialize","params":{"clientInfo":{"name":"@DISTRO_ID@","title":"@DISTRO_NAME@","version":"1"}}})");
        }
    });
    const QStringList arguments = kind == AgentUsageKind::Claude
        // Print mode with no tools, no hooks, no servers, no settings and no
        // session saved.
        ? QStringList{u"--print"_s, u"--input-format"_s, u"stream-json"_s, u"--output-format"_s, u"stream-json"_s, u"--verbose"_s,
                      u"--no-session-persistence"_s, u"--tools"_s, QString(), u"--strict-mcp-config"_s, u"--mcp-config"_s,
                      u"{\"mcpServers\":{}}"_s, u"--setting-sources"_s, QString(), u"--settings"_s, u"{\"disableAllHooks\":true}"_s}
        : QStringList{u"-c"_s, u"features.plugins=false"_s, u"app-server"_s};
    m_timeout.start();
    m_process->start(program, arguments);
}

void AgentUsageProbe::send(const QByteArray &message)
{
    if (m_process) {
        m_process->write(message + '\n');
    }
}

void AgentUsageProbe::read()
{
    if (!m_process) {
        return;
    }
    m_buffer += m_process->readAllStandardOutput();
    qsizetype end;
    while (m_process && (end = m_buffer.indexOf('\n')) >= 0) {
        const QByteArray line = m_buffer.left(end);
        m_buffer.remove(0, end + 1);
        AgentUsageAnswer answer;
        if (m_kind == AgentUsageKind::Claude ? parseClaudeUsage(line, answer) : parseCodexUsage(line, answer)) {
            finish(answer);
        } else if (m_kind == AgentUsageKind::Codex && QJsonDocument::fromJson(line).object()[u"id"_s].toInt() == 1) {
            send(R"({"method":"initialized"})");
            send(R"({"id":2,"method":"account/rateLimits/read"})");
        }
    }
    if (m_buffer.size() > 1024 * 1024) {
        finish({});
    }
}

void AgentUsageProbe::finish(const AgentUsageAnswer &answer)
{
    if (!m_process) {
        return;
    }
    m_timeout.stop();
    QProcess *process = std::exchange(m_process, nullptr);
    process->disconnect(this);
    m_buffer.clear();
    if (process->state() != QProcess::NotRunning) {
        // Its input closed, it ends on its own; if not, it is ended.
        connect(process, &QProcess::finished, process, &QObject::deleteLater);
        process->closeWriteChannel();
        QTimer::singleShot(3000, process, &QProcess::kill);
    } else {
        process->deleteLater();
    }
    Q_EMIT answered(answer);
}
