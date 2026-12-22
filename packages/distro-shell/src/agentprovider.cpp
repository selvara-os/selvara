/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "agentprovider.h"

#include <QAtomicInt>
#include <QCollator>
#include <QDateTime>
#include <QDir>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QSqlDatabase>
#include <QSqlError>
#include <QSqlQuery>

#include <algorithm>

using namespace Qt::StringLiterals;

void AgentTurn::openAt(qint64 time)
{
    open = true;
    startedAt = time;
    endedAt = 0;
    outcome = None;
    tools.clear();
    continues = false;
}

void AgentTurn::close(qint64 time, Outcome how)
{
    tools.clear();
    continues = false;
    if (!open) {
        return;
    }
    open = false;
    endedAt = std::max(time, startedAt);
    outcome = how;
    ++closed;
}

namespace
{
QJsonObject objectOf(const QByteArray &line)
{
    return QJsonDocument::fromJson(line).object();
}

qint64 timeOf(const QJsonValue &value, qint64 fallback)
{
    const QDateTime time = QDateTime::fromString(value.toString(), Qt::ISODateWithMs);
    return time.isValid() ? time.toMSecsSinceEpoch() : fallback;
}

void take(QString &field, const QJsonValue &value)
{
    const QString text = value.toString();
    if (!text.isEmpty()) {
        field = text;
    }
}

// Looked at to know what a user line is, and not kept.
bool startsWithMarker(const QJsonValue &content, QLatin1StringView marker)
{
    if (content.isString()) {
        return content.toString().startsWith(marker);
    }
    const QJsonArray blocks = content.toArray();
    return std::any_of(blocks.begin(), blocks.end(), [marker](const QJsonValue &block) {
        return block[u"type"_s].toString() == u"text"_s && block[u"text"_s].toString().startsWith(marker);
    });
}
}

void parseClaudeLine(const QByteArray &line, AgentTurn &turn, qint64 fallbackTime)
{
    const QJsonObject object = objectOf(line);
    const QString type = object[u"type"_s].toString();
    if (type != u"user"_s && type != u"assistant"_s) {
        return;
    }
    if (object[u"isSidechain"_s].toBool()) {
        return;
    }
    take(turn.sessionId, object[u"sessionId"_s]);
    take(turn.cwd, object[u"cwd"_s]);
    const qint64 time = timeOf(object[u"timestamp"_s], fallbackTime);
    turn.lastActivity = std::max(turn.lastActivity, time);
    const QJsonObject message = object[u"message"_s].toObject();
    const QJsonValue content = message[u"content"_s];

    if (type == u"user"_s) {
        bool result = false;
        for (const QJsonValue &block : content.toArray()) {
            if (block[u"type"_s].toString() == u"tool_result"_s) {
                turn.tools.remove(block[u"tool_use_id"_s].toString());
                result = true;
            }
        }
        if (startsWithMarker(content, "[Request interrupted by user"_L1)) {
            turn.close(time, AgentTurn::Interrupted);
        } else if (startsWithMarker(content, "<local-command-std"_L1)) {
            // A command of the program itself: no reply follows it.
            turn.close(time, AgentTurn::Dropped);
        } else if (!result && !object[u"isMeta"_s].toBool() && !turn.open) {
            turn.openAt(time);
        }
        return;
    }

    if (object[u"isApiErrorMessage"_s].toBool()) {
        turn.close(time, AgentTurn::Failed);
        return;
    }
    QStringList asked;
    for (const QJsonValue &block : content.toArray()) {
        if (block[u"type"_s].toString() == u"tool_use"_s) {
            asked << block[u"id"_s].toString();
        }
    }
    const QString stop = message[u"stop_reason"_s].toString();
    const bool closing = stop == u"end_turn"_s || stop == u"stop_sequence"_s || stop == u"max_tokens"_s || stop == u"refusal"_s;
    if (closing) {
        turn.close(time, AgentTurn::Finished);
        return;
    }
    // Work going on in a turn whose opening line was not read.
    if (!turn.open && (!asked.isEmpty() || stop == u"tool_use"_s)) {
        turn.openAt(time);
    }
    for (const QString &id : std::as_const(asked)) {
        turn.tools.insert(id);
    }
}

// Codex: {"timestamp", "type", "payload"} (codex-rs rollout files).
void parseCodexLine(const QByteArray &line, AgentTurn &turn, qint64 fallbackTime)
{
    const QJsonObject object = objectOf(line);
    const QString type = object[u"type"_s].toString();
    const QJsonObject payload = object[u"payload"_s].toObject();
    const qint64 time = timeOf(object[u"timestamp"_s], fallbackTime);
    if (type == u"session_meta"_s) {
        take(turn.sessionId, payload[u"id"_s]);
        take(turn.cwd, payload[u"cwd"_s]);
        const QJsonObject source = payload[u"source"_s].toObject();
        turn.ignored = source.contains(u"subagent"_s) || source.contains(u"internal"_s);
        return;
    }
    if (type == u"turn_context"_s) {
        take(turn.cwd, payload[u"cwd"_s]);
        return;
    }
    if (!object.isEmpty()) {
        turn.lastActivity = std::max(turn.lastActivity, time);
    }
    if (type != u"event_msg"_s) {
        return;
    }
    const QString event = payload[u"type"_s].toString();
    if (event == u"task_started"_s || event == u"turn_started"_s) {
        turn.openAt(time);
    } else if (event == u"task_complete"_s || event == u"turn_complete"_s) {
        turn.close(time, AgentTurn::Finished);
    } else if (event == u"turn_aborted"_s) {
        turn.close(time, AgentTurn::Interrupted);
    }
}

// GitHub Copilot CLI: {"type", "timestamp", "agentId", "data"}
// (session-state/<id>/events.jsonl). A prompt takes several model steps; the
// turn ends with the step that asks for no tool.
void parseCopilotLine(const QByteArray &line, AgentTurn &turn, qint64 fallbackTime)
{
    const QJsonObject object = objectOf(line);
    const QString type = object[u"type"_s].toString();
    if (type.isEmpty() || !object[u"agentId"_s].toString().isEmpty()) {
        return;
    }
    const QJsonObject data = object[u"data"_s].toObject();
    const qint64 time = timeOf(object[u"timestamp"_s], fallbackTime);
    turn.lastActivity = std::max(turn.lastActivity, time);
    if (type == u"session.start"_s) {
        take(turn.sessionId, data[u"sessionId"_s]);
        take(turn.cwd, data[u"context"_s][u"cwd"_s]);
    } else if (type == u"session.context_changed"_s) {
        take(turn.cwd, data[u"cwd"_s]);
    } else if (type == u"user.message"_s || type == u"assistant.turn_start"_s) {
        if (!turn.open) {
            turn.openAt(time);
        }
        turn.continues = false;
    } else if (type == u"assistant.message"_s) {
        const QString phase = data[u"phase"_s].toString();
        turn.continues = !data[u"toolRequests"_s].toArray().isEmpty() || phase == u"thinking"_s || phase == u"commentary"_s;
    } else if (type == u"assistant.turn_end"_s) {
        if (!turn.continues) {
            turn.close(time, AgentTurn::Finished);
        }
    } else if (type == u"abort"_s) {
        turn.close(time, AgentTurn::Interrupted);
    } else if (type == u"session.shutdown"_s) {
        turn.close(time, AgentTurn::Dropped);
    }
}

bool readOpenCodeDatabase(const QString &path, QList<AgentTurn> &sessions, qint64 now)
{
    // A step that asked for tools is followed by the next one at once; with
    // none after this long, the turn was stopped.
    constexpr qint64 settle = 30000;
    static QAtomicInt serial;
    const QString connection = u"agents-opencode-%1"_s.arg(serial.fetchAndAddRelaxed(1));
    bool read = false;
    {
        QSqlDatabase database = QSqlDatabase::addDatabase(u"QSQLITE"_s, connection);
        database.setDatabaseName(path);
        database.setConnectOptions(u"QSQLITE_OPEN_READONLY;QSQLITE_BUSY_TIMEOUT=200"_s);
        if (database.open()) {
            QSqlQuery query(database);
            query.setForwardOnly(true);
            read = query.exec(
                u"SELECT m.session_id, s.directory, m.time_created, m.time_updated,"
                " json_extract(m.data, '$.role'), json_extract(m.data, '$.time.created'),"
                " json_extract(m.data, '$.time.completed'), json_extract(m.data, '$.finish'),"
                " json_type(m.data, '$.error') IS NOT NULL"
                " FROM (SELECT * FROM message ORDER BY rowid DESC LIMIT 200) m"
                " JOIN session s ON s.id = m.session_id"
                " WHERE s.parent_id IS NULL AND json_valid(m.data)"
                " ORDER BY m.time_created, m.id"_s);
            QHash<QString, AgentTurn> found;
            while (read && query.next()) {
                const QString id = query.value(0).toString();
                AgentTurn &turn = found[id];
                turn.sessionId = id;
                turn.cwd = query.value(1).toString();
                const qint64 updated = query.value(3).toLongLong();
                turn.lastActivity = std::max(turn.lastActivity, updated);
                const QString role = query.value(4).toString();
                const qint64 created = query.value(5).isNull() ? query.value(2).toLongLong() : query.value(5).toLongLong();
                const qint64 completed = query.value(6).toLongLong();
                const QString finish = query.value(7).toString();
                if (role == u"user"_s) {
                    // A new prompt: what ran before is over.
                    turn.close(created, AgentTurn::Dropped);
                    turn.openAt(created);
                } else if (role == u"assistant"_s) {
                    if (!turn.open) {
                        turn.openAt(created);
                    }
                    if (query.value(8).toBool()) {
                        turn.close(completed > 0 ? completed : updated, AgentTurn::Failed);
                    } else if (completed > 0 && finish != u"tool-calls"_s && finish != u"unknown"_s) {
                        turn.close(completed, AgentTurn::Finished);
                    } else if (completed > 0) {
                        turn.continues = true;
                    } else {
                        turn.continues = false;
                    }
                }
            }
            if (read) {
                for (AgentTurn &turn : found) {
                    if (turn.open && turn.continues && now - turn.lastActivity > settle) {
                        turn.close(turn.lastActivity, AgentTurn::Dropped);
                    }
                    // The count of ended turns starts again with each read:
                    // the end time tells one end from another.
                    turn.closed = turn.open ? 0 : static_cast<quint32>(turn.endedAt / 1000);
                    sessions.append(turn);
                }
            }
        }
    }
    QSqlDatabase::removeDatabase(connection);
    return read;
}

AgentPlaces AgentPlaces::system()
{
    return {QDir::homePath(), QProcessEnvironment::systemEnvironment(), u"/usr/lib/chatgpt/resources/codex"_s};
}

bool AgentProvider::isLog(const QString &fileName) const
{
    if (id == u"codex"_s) {
        return fileName.startsWith(u"rollout-"_s) && fileName.endsWith(u".jsonl"_s);
    }
    if (id == u"copilot"_s) {
        return fileName == u"events.jsonl"_s;
    }
    if (source == AgentSource::OpenCodeDatabase) {
        return fileName == u"opencode.db"_s || fileName == u"opencode.db-wal"_s;
    }
    return fileName.endsWith(u".jsonl"_s);
}

QString AgentProvider::sessionFromPath(const QString &path) const
{
    const QFileInfo info(path);
    return id == u"copilot"_s ? info.dir().dirName() : info.completeBaseName();
}

QList<AgentProvider> agentProviders(const AgentPlaces &places)
{
    const auto variable = [&places](const QString &name, const QString &fallback) {
        const QString value = places.environment.value(name);
        return value.isEmpty() ? fallback : value;
    };
    const QString config = variable(u"XDG_CONFIG_HOME"_s, places.home + u"/.config"_s);
    const QString data = variable(u"XDG_DATA_HOME"_s, places.home + u"/.local/share"_s);

    AgentProvider claude{u"claude"_s, u"Claude"_s, AgentSource::JsonLines, AgentUsageKind::Claude, parseClaudeLine, 1, {u"claude"_s}, {}};
    const QString claudeHome = places.environment.value(u"CLAUDE_CONFIG_DIR"_s);
    if (!claudeHome.isEmpty()) {
        claude.roots << claudeHome + u"/projects"_s;
    }
    claude.roots << places.home + u"/.claude/projects"_s << config + u"/claude/projects"_s;
    claude.roots.removeDuplicates();

    const QString codexHome = variable(u"CODEX_HOME"_s, places.home + u"/.codex"_s);
    const AgentProvider codex{u"codex"_s, u"Codex"_s, AgentSource::JsonLines, AgentUsageKind::Codex, parseCodexLine, 3, {u"codex"_s},
                              {codexHome + u"/sessions"_s}};
    const AgentProvider opencode{u"opencode"_s, u"OpenCode"_s, AgentSource::OpenCodeDatabase, AgentUsageKind::NoUsage, nullptr, 0,
                                 {u"opencode"_s}, {data + u"/opencode"_s}};
    const AgentProvider copilot{u"copilot"_s, u"Copilot"_s, AgentSource::JsonLines, AgentUsageKind::NoUsage, parseCopilotLine, 1,
                                {u"copilot"_s}, {places.home + u"/.copilot/session-state"_s}};
    return {claude, codex, opencode, copilot};
}

QString agentExecutable(const AgentProvider &provider, const AgentPlaces &places)
{
    QStringList folders = places.environment.value(u"PATH"_s).split(u':', Qt::SkipEmptyParts);
    for (const auto *extra : {"/.local/bin", "/bin", "/.npm-global/bin", "/.opencode/bin", "/.claude/local"}) {
        folders << places.home + QLatin1StringView(extra);
    }
    for (const QString &command : provider.commands) {
        for (const QString &folder : std::as_const(folders)) {
            const QFileInfo file(folder + u'/' + command);
            if (file.isFile() && file.isExecutable()) {
                return file.absoluteFilePath();
            }
        }
    }
    if (provider.id == u"codex"_s) {
        const QFileInfo bundled(places.bundledCodex);
        return bundled.isFile() && bundled.isExecutable() ? bundled.absoluteFilePath() : QString();
    }
    if (provider.id != u"claude"_s) {
        return {};
    }
    // The desktop application brings its own copy, one folder per version
    // and, in newer ones, one per build.
    const QString config = places.environment.value(u"XDG_CONFIG_HOME"_s);
    const QDir bundled((config.isEmpty() ? places.home + u"/.config"_s : config) + u"/Claude/claude-code"_s);
    QStringList versions = bundled.entryList(QDir::Dirs | QDir::NoDotAndDotDot);
    QCollator numbers;
    numbers.setNumericMode(true);
    std::sort(versions.begin(), versions.end(), [&numbers](const QString &a, const QString &b) {
        return numbers.compare(a, b) > 0;
    });
    for (const QString &version : std::as_const(versions)) {
        const QDir folder(bundled.filePath(version));
        QStringList candidates{folder.filePath(u"claude"_s)};
        for (const QString &build : folder.entryList(QDir::Dirs | QDir::NoDotAndDotDot, QDir::Time)) {
            candidates << folder.filePath(build + u"/claude"_s);
        }
        for (const QString &candidate : std::as_const(candidates)) {
            const QFileInfo file(candidate);
            if (file.isFile() && file.isExecutable()) {
                return candidate;
            }
        }
    }
    return {};
}

bool agentPresent(const AgentProvider &provider, const AgentPlaces &places)
{
    const bool logs = std::any_of(provider.roots.begin(), provider.roots.end(), [&provider](const QString &root) {
        return provider.source == AgentSource::OpenCodeDatabase ? QFileInfo::exists(root + u"/opencode.db"_s) : QFileInfo(root).isDir();
    });
    return (logs || provider.id == u"codex"_s) && !agentExecutable(provider, places).isEmpty();
}
