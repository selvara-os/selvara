/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

// The coding agents, on invented log lines, folders and processes of the
// test's own. Nothing of the person's is read and nothing is asked of any
// service.

#include "agentactivity.h"

#include <KConfigGroup>

#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QSignalSpy>
#include <QSqlDatabase>
#include <QSqlQuery>
#include <QTemporaryDir>
#include <QTest>

#include <unistd.h>

using namespace Qt::StringLiterals;

namespace
{
QByteArray stamp(qint64 offsetMs = 0)
{
    return QDateTime::currentDateTimeUtc().addMSecs(offsetMs).toString(Qt::ISODateWithMs).toLatin1();
}

QByteArray claudeUser(qint64 offset = 0, const QByteArray &extra = {}, const QByteArray &content = "\"invented\"")
{
    return "{\"type\":\"user\",\"sessionId\":\"s1\",\"cwd\":\"/work/orchard\",\"timestamp\":\"" + stamp(offset) + "\"" + extra
        + ",\"message\":{\"role\":\"user\",\"content\":" + content + "}}";
}

QByteArray claudeReply(const QByteArray &stop, const QByteArray &content = "[]", qint64 offset = 0)
{
    return "{\"type\":\"assistant\",\"sessionId\":\"s1\",\"cwd\":\"/work/orchard\",\"timestamp\":\"" + stamp(offset)
        + "\",\"message\":{\"stop_reason\":" + stop + ",\"content\":" + content + "}}";
}

QByteArray codex(const QByteArray &type, const QByteArray &payload)
{
    return "{\"timestamp\":\"" + stamp() + "\",\"type\":\"" + type + "\",\"payload\":" + payload + "}";
}

QByteArray copilot(const QByteArray &type, const QByteArray &data = "{}", const QByteArray &extra = {})
{
    return "{\"type\":\"" + type + "\",\"timestamp\":\"" + stamp() + "\"" + extra + ",\"data\":" + data + "}";
}

void write(const QString &path, const QByteArray &content, bool append = false)
{
    QDir().mkpath(QFileInfo(path).path());
    QFile file(path);
    QVERIFY(file.open(append ? QIODevice::Append : QIODevice::WriteOnly));
    file.write(content);
}

void program(const QString &path, const QByteArray &script = "#!/bin/sh\nexit 0\n")
{
    write(path, script);
    QFile::setPermissions(path, QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner);
}

// A home, a PATH and a process list of the test's own.
struct World {
    QTemporaryDir root;
    QString home = root.path() + u"/home"_s;
    QString proc = root.path() + u"/proc"_s;
    World()
    {
        QDir().mkpath(home);
        QDir().mkpath(proc);
    }
    AgentWatcher::Options options() const
    {
        AgentWatcher::Options options;
        options.places.home = home;
        options.places.bundledCodex.clear();
        options.places.environment = QProcessEnvironment();
        options.places.environment.insert(u"PATH"_s, root.path() + u"/bin"_s);
        options.processDirectory = proc;
        options.livenessIntervalMs = 100000;
        return options;
    }
    void install(const QString &command) const
    {
        program(root.path() + u"/bin/"_s + command);
    }
    void process(int pid, int parent, const QByteArray &command, const QString &cwd) const
    {
        const QString folder = proc + u'/' + QString::number(pid);
        write(folder + u"/cmdline"_s, command + '\0');
        write(folder + u"/stat"_s, QByteArray::number(pid) + " (a name) S " + QByteArray::number(parent) + " 0 0");
        QFile::link(cwd, folder + u"/cwd"_s);
    }
    QString log() const
    {
        return home + u"/.claude/projects/-work-orchard/s1.jsonl"_s;
    }
};
}

class AgentTest : public QObject
{
    Q_OBJECT

private Q_SLOTS:
    void claudeTurns()
    {
        AgentTurn turn;
        parseClaudeLine(claudeUser(0, ",\"isMeta\":true"), turn, 0);
        parseClaudeLine(claudeUser(0, ",\"isSidechain\":true"), turn, 0);
        QVERIFY(!turn.open);
        parseClaudeLine(claudeUser(), turn, 0);
        QVERIFY(turn.open);
        QCOMPARE(turn.cwd, u"/work/orchard"_s);
        QCOMPARE(turn.sessionId, u"s1"_s);
        parseClaudeLine(claudeReply("\"tool_use\"", "[{\"type\":\"tool_use\",\"id\":\"t1\"}]"), turn, 0);
        QCOMPARE(turn.tools.size(), 1);
        parseClaudeLine(claudeUser(0, {}, "[{\"type\":\"tool_result\",\"tool_use_id\":\"t1\"}]"), turn, 0);
        QVERIFY(turn.open);
        QVERIFY(turn.tools.isEmpty());
        for (const char *stop : {"\"end_turn\"", "\"stop_sequence\"", "\"max_tokens\"", "\"refusal\""}) {
            parseClaudeLine(claudeUser(), turn, 0);
            parseClaudeLine(claudeReply(stop), turn, 0);
            QVERIFY(!turn.open);
            QCOMPARE(turn.outcome, AgentTurn::Finished);
        }
        parseClaudeLine(claudeUser(), turn, 0);
        parseClaudeLine(claudeUser(0, {}, "[{\"type\":\"text\",\"text\":\"[Request interrupted by user]\"}]"), turn, 0);
        QCOMPARE(turn.outcome, AgentTurn::Interrupted);
        parseClaudeLine(claudeUser(), turn, 0);
        parseClaudeLine(claudeUser(0, {}, "\"<local-command-stdout></local-command-stdout>\""), turn, 0);
        QCOMPARE(turn.outcome, AgentTurn::Dropped);
        parseClaudeLine("not a line", turn, 0);
        QVERIFY(!turn.open);
    }

    void bundledCodexWithoutPathOrLogs()
    {
        World world;
        auto options = world.options();
        options.places.bundledCodex = world.root.path() + u"/resources/codex"_s;
        const auto codex = agentProviders(options.places).at(1);
        QVERIFY(!agentPresent(codex, options.places));
        program(options.places.bundledCodex, "#!/bin/sh\nexit 1\n");
        QCOMPARE(agentExecutable(codex, options.places), options.places.bundledCodex);
        QVERIFY(agentPresent(codex, options.places));
        {
            AgentActivity activity({options, KSharedConfig::openConfig(world.root.path() + u"/rc"_s, KConfig::SimpleConfig),
                                    world.root.path() + u"/usage"_s});
            QTRY_COMPARE(activity.usage().size(), 1);
            activity.setUsageShown(true);
            QTRY_COMPARE(activity.usage().value(0).toMap().value(u"state"_s).toString(), u"failed"_s);
            QCOMPARE(activity.usage().value(0).toMap().value(u"provider"_s).toString(), u"codex"_s);
        }
        world.install(u"codex"_s);
        QCOMPARE(agentExecutable(codex, options.places), world.root.path() + u"/bin/codex"_s);
    }

    void codexTurns()
    {
        AgentTurn turn;
        parseCodexLine(codex("session_meta", "{\"id\":\"c1\",\"cwd\":\"/work/grove\",\"source\":\"cli\"}"), turn, 0);
        QVERIFY(!turn.ignored);
        parseCodexLine(codex("event_msg", "{\"type\":\"task_started\"}"), turn, 0);
        QVERIFY(turn.open);
        parseCodexLine(codex("turn_context", "{\"cwd\":\"/work/grove/sub\"}"), turn, 0);
        QCOMPARE(turn.cwd, u"/work/grove/sub"_s);
        parseCodexLine(codex("event_msg", "{\"type\":\"task_complete\"}"), turn, 0);
        QCOMPARE(turn.outcome, AgentTurn::Finished);
        parseCodexLine(codex("event_msg", "{\"type\":\"turn_started\"}"), turn, 0);
        parseCodexLine(codex("event_msg", "{\"type\":\"turn_aborted\"}"), turn, 0);
        QCOMPARE(turn.outcome, AgentTurn::Interrupted);
        parseCodexLine(codex("session_meta", "{\"source\":{\"subagent\":{}}}"), turn, 0);
        QVERIFY(turn.ignored);
    }

    void copilotTurns()
    {
        AgentTurn turn;
        parseCopilotLine(copilot("session.start", "{\"sessionId\":\"p1\",\"context\":{\"cwd\":\"/work/fern\"}}"), turn, 0);
        parseCopilotLine(copilot("user.message", "{}", ",\"agentId\":\"helper\""), turn, 0);
        QVERIFY(!turn.open);
        parseCopilotLine(copilot("user.message"), turn, 0);
        parseCopilotLine(copilot("assistant.turn_start"), turn, 0);
        parseCopilotLine(copilot("assistant.message", "{\"toolRequests\":[{}]}"), turn, 0);
        parseCopilotLine(copilot("assistant.turn_end"), turn, 0);
        QVERIFY(turn.open);
        parseCopilotLine(copilot("assistant.turn_start"), turn, 0);
        parseCopilotLine(copilot("assistant.message", "{\"toolRequests\":[]}"), turn, 0);
        parseCopilotLine(copilot("assistant.turn_end"), turn, 0);
        QCOMPARE(turn.outcome, AgentTurn::Finished);
        parseCopilotLine(copilot("user.message"), turn, 0);
        parseCopilotLine(copilot("abort"), turn, 0);
        QCOMPARE(turn.outcome, AgentTurn::Interrupted);
    }

    void openCodeTurns()
    {
        QTemporaryDir folder;
        const QString path = folder.filePath(u"opencode.db"_s);
        const qint64 now = QDateTime::currentMSecsSinceEpoch();
        {
            QSqlDatabase database = QSqlDatabase::addDatabase(u"QSQLITE"_s, u"maker"_s);
            database.setDatabaseName(path);
            QVERIFY(database.open());
            QSqlQuery query(database);
            QVERIFY(query.exec(u"CREATE TABLE session (id text primary key, parent_id text, directory text)"_s));
            QVERIFY(query.exec(u"CREATE TABLE message (id text primary key, session_id text, time_created integer, time_updated integer, data text)"_s));
            QVERIFY(query.exec(u"INSERT INTO session VALUES ('a', NULL, '/work/moss'), ('b', 'a', '/work/moss')"_s));
            const auto message = [&](const QString &id, const QString &session, const QString &data) {
                QVERIFY(query.exec(u"INSERT INTO message VALUES ('%1', '%2', %3, %3, '%4')"_s.arg(id, session).arg(now).arg(data)));
            };
            message(u"m1"_s, u"a"_s, u"{\"role\":\"user\",\"time\":{\"created\":%1}}"_s.arg(now));
            message(u"m2"_s, u"a"_s, u"{\"role\":\"assistant\",\"time\":{\"created\":%1}}"_s.arg(now));
            message(u"m3"_s, u"b"_s, u"{\"role\":\"user\",\"time\":{\"created\":%1}}"_s.arg(now));
        }
        QList<AgentTurn> turns;
        QVERIFY(readOpenCodeDatabase(path, turns, now));
        QCOMPARE(turns.size(), 1);
        QVERIFY(turns.first().open);
        QCOMPARE(turns.first().cwd, u"/work/moss"_s);
        {
            QSqlQuery query(QSqlDatabase::database(u"maker"_s));
            QVERIFY(query.exec(u"UPDATE message SET data = '{\"role\":\"assistant\",\"time\":{\"created\":%1,\"completed\":%1},\"finish\":\"stop\"}' WHERE id = 'm2'"_s.arg(now)));
        }
        turns.clear();
        QVERIFY(readOpenCodeDatabase(path, turns, now));
        QVERIFY(!turns.first().open);
        QCOMPARE(turns.first().outcome, AgentTurn::Finished);
        QSqlDatabase::database(u"maker"_s).close();
        QSqlDatabase::removeDatabase(u"maker"_s);
        turns.clear();
        QVERIFY(!readOpenCodeDatabase(folder.filePath(u"missing.db"_s), turns, now));
    }

    void nothingInstalledCostsNothing()
    {
        World world;
        // Logs without a command, and a command without logs.
        write(world.log(), claudeUser() + '\n');
        world.install(u"copilot"_s);
        AgentWatcher watcher(world.options());
        watcher.start();
        QVERIFY(watcher.presentProviders().isEmpty());
        QCOMPARE(watcher.watchCount(), 0);
        QVERIFY(!watcher.polling());
    }

    void followsALog()
    {
        World world;
        world.install(u"claude"_s);
        // A turn that ended before the start says nothing.
        write(world.log(), claudeUser() + '\n' + claudeReply("\"end_turn\"") + '\n');
        world.process(300, 200, "/usr/bin/claude", u"/work/orchard"_s);
        world.process(200, 1, "/usr/bin/alacritty", u"/work"_s);
        AgentWatcher watcher(world.options());
        QSignalSpy sessions(&watcher, &AgentWatcher::sessionsChanged);
        QSignalSpy finished(&watcher, &AgentWatcher::turnFinished);
        watcher.start();
        QCOMPARE(watcher.presentProviders(), QStringList{u"claude"_s});
        QCOMPARE(finished.size(), 0);
        QVERIFY(!watcher.polling());
        // A line written in two halves.
        const QByteArray line = claudeUser(-84000) + '\n';
        write(world.log(), line.left(20), true);
        watcher.flush();
        write(world.log(), line.mid(20), true);
        watcher.flush();
        QCOMPARE(sessions.size(), 1);
        const auto running = sessions.last().first().value<QList<AgentSession>>();
        QCOMPARE(running.size(), 1);
        QCOMPARE(running.first().folder, u"orchard"_s);
        QCOMPARE(running.first().pids, (QList<int>{300, 200}));
        QVERIFY(watcher.polling());
        write(world.log(), claudeReply("\"end_turn\"") + '\n', true);
        watcher.flush();
        QCOMPARE(finished.size(), 1);
        const auto done = finished.first().first().value<AgentSession>();
        QVERIFY(done.endedAt - done.startedAt >= 83000);
        QCOMPARE(done.pids, (QList<int>{300, 200}));
        QVERIFY(!watcher.polling());
        // A new project folder, made while watching.
        const QString second = world.home + u"/.claude/projects/-work-reed/s2.jsonl"_s;
        write(second, claudeUser() + '\n');
        QTRY_COMPARE(sessions.last().first().value<QList<AgentSession>>().size(), 1);
        watcher.stop();
        QCOMPARE(watcher.watchCount(), 0);
    }

    void aDeadProcessClosesTheTurn()
    {
        World world;
        world.install(u"claude"_s);
        write(world.log(), claudeUser() + '\n');
        AgentWatcher watcher(world.options());
        QSignalSpy sessions(&watcher, &AgentWatcher::sessionsChanged);
        QSignalSpy finished(&watcher, &AgentWatcher::turnFinished);
        watcher.start();
        QCOMPARE(sessions.size(), 0);
        QVERIFY(!watcher.polling());
        QCOMPARE(finished.size(), 0);
    }

    void usageAnswers()
    {
        AgentUsageAnswer answer;
        QVERIFY(!parseClaudeUsage("{\"type\":\"control_response\",\"response\":{\"request_id\":\"initialize\"}}", answer));
        QVERIFY(parseClaudeUsage("{\"type\":\"control_response\",\"response\":{\"subtype\":\"success\",\"request_id\":\"usage\","
                                 "\"response\":{\"rate_limits_available\":true,\"rate_limits\":{\"five_hour\":{\"utilization\":42,"
                                 "\"resets_at\":\"2030-01-01T10:00:00Z\"},\"seven_day\":{\"utilization\":7,\"resets_at\":null},"
                                 "\"seven_day_opus\":null}}}}",
                                 answer));
        QCOMPARE(answer.state, AgentUsageAnswer::Ready);
        QCOMPARE(answer.windows.size(), 2);
        QCOMPARE(answer.windows.first().toMap().value(u"used"_s).toDouble(), 42.0);
        // The answer of Claude Code 2.1.330 with no account.
        QVERIFY(parseClaudeUsage("{\"type\":\"control_response\",\"response\":{\"subtype\":\"success\",\"request_id\":\"usage\","
                                 "\"response\":{\"subscription_type\":null,\"rate_limits_available\":false,\"rate_limits\":null}}}",
                                 answer));
        QCOMPARE(answer.state, AgentUsageAnswer::NoLimits);
        QVERIFY(parseCodexUsage("{\"id\":2,\"result\":{\"rateLimits\":{\"primary\":{\"usedPercent\":12,\"windowDurationMins\":300,"
                                "\"resetsAt\":1900000000},\"secondary\":null}}}",
                                answer));
        QCOMPARE(answer.windows.size(), 1);
        QVERIFY(parseCodexUsage("{\"id\":2,\"error\":{}}", answer));
        QCOMPARE(answer.state, AgentUsageAnswer::Failed);
        QProcessEnvironment environment;
        environment.insert(u"ANTHROPIC_API_KEY"_s, u"invented"_s);
        environment.insert(u"CLAUDECODE"_s, u"1"_s);
        environment.insert(u"CLAUDE_CONFIG_DIR"_s, u"/x"_s);
        const QProcessEnvironment clean = agentUsageEnvironment(environment);
        QVERIFY(!clean.contains(u"ANTHROPIC_API_KEY"_s));
        QVERIFY(!clean.contains(u"CLAUDECODE"_s));
        QVERIFY(clean.contains(u"CLAUDE_CONFIG_DIR"_s));
    }

    // Asked only while shown, of a stand-in command, and not again at once.
    void usageOnlyWhileShown()
    {
        World world;
        const QString count = world.root.path() + u"/asked"_s;
        program(world.root.path() + u"/bin/claude"_s,
                "#!/bin/sh\necho x >> '" + count.toUtf8()
                    + "'\necho '{\"type\":\"control_response\",\"response\":{\"subtype\":\"success\",\"request_id\":\"usage\","
                      "\"response\":{\"rate_limits_available\":true,\"rate_limits\":{\"five_hour\":{\"utilization\":5,\"resets_at\":null}}}}}'\n");
        write(world.log(), "\n");
        AgentActivity::Options options{world.options(), KSharedConfig::openConfig(world.root.path() + u"/rc"_s, KConfig::SimpleConfig),
                                       world.root.path() + u"/usage"_s};
        AgentActivity activity(options);
        QTRY_COMPARE(activity.usage().size(), 1);
        QTest::qWait(200);
        QVERIFY(!QFile::exists(count));
        activity.setUsageShown(true);
        QTRY_COMPARE(activity.usage().first().toMap().value(u"state"_s).toString(), u"ready"_s);
        activity.setUsageShown(false);
        activity.setUsageShown(true);
        QTest::qWait(200);
        QFile asked(count);
        QVERIFY(asked.open(QIODevice::ReadOnly));
        QCOMPARE(asked.readAll(), QByteArray("x\n"));

        // A taskbar widget watches like the card, and no more often.
        activity.setUsageShown(false);
        {
            QObject widget;
            activity.setUsageViewer(&widget, true);
            activity.setUsageViewer(&widget, true);
            QTest::qWait(200);
        }
        QFile again(count);
        QVERIFY(again.open(QIODevice::ReadOnly));
        QCOMPARE(again.readAll(), QByteArray("x\n"));
    }

    // Figures grow old: a card that opens asks again, a failed question
    // keeps them, and a window that started again is asked for at once.
    void usageIsFreshAndSaysItsAge()
    {
        World world;
        const QString count = world.root.path() + u"/asked"_s;
        const QByteArray resets = QDateTime::currentDateTimeUtc().addSecs(2).toString(Qt::ISODateWithMs).toUtf8();
        // The first answer, then a newer one, then nothing at all.
        program(world.root.path() + u"/bin/claude"_s,
                "#!/bin/sh\necho x >> '" + count.toUtf8() + "'\nn=$(/usr/bin/wc -l < '" + count.toUtf8() + "')\n[ \"$n\" -ge 3 ] && exit 1\n"
                "echo '{\"type\":\"control_response\",\"response\":{\"subtype\":\"success\",\"request_id\":\"usage\","
                "\"response\":{\"rate_limits_available\":true,\"rate_limits\":{\"five_hour\":{\"utilization\":'\"${n}0\"',\"resets_at\":\""
                    + resets + "\"}}}}}'\n");
        write(world.log(), "\n");
        AgentActivity::Options options{world.options(), KSharedConfig::openConfig(world.root.path() + u"/rc"_s, KConfig::SimpleConfig),
                                       world.root.path() + u"/usage"_s, 600000, 200};
        AgentActivity activity(options);
        QTRY_COMPARE(activity.usage().size(), 1);
        const auto account = [&activity] {
            return activity.usage().first().toMap();
        };
        const auto used = [&account] {
            return account().value(u"windows"_s).toList().value(0).toMap().value(u"used"_s).toInt();
        };
        activity.setUsageShown(true);
        QTRY_COMPARE(used(), 10);
        QVERIFY(account().value(u"answeredAt"_s).toLongLong() > 0);
        // Fresh figures are not asked for again; old ones are.
        activity.refreshUsage();
        QCOMPARE(account().value(u"asking"_s).toBool(), false);
        QTest::qWait(300);
        activity.refreshUsage();
        // The old figures stay while the question is out.
        QCOMPARE(account().value(u"asking"_s).toBool(), true);
        QCOMPARE(used(), 10);
        QTRY_COMPARE(used(), 20);
        const qint64 answered = account().value(u"answeredAt"_s).toLongLong();
        // The window starts again long before the interval: asked at once,
        // and that question fails.
        QTRY_COMPARE_WITH_TIMEOUT(account().value(u"state"_s).toString(), u"failed"_s, 15000);
        QCOMPARE(used(), 20);
        QCOMPARE(account().value(u"answeredAt"_s).toLongLong(), answered);
        QCOMPARE(account().value(u"windows"_s).toList().value(0).toMap().value(u"expired"_s).toBool(), true);
        // And only once for that reset.
        QTest::qWait(500);
        QFile asked(count);
        QVERIFY(asked.open(QIODevice::ReadOnly));
        QCOMPARE(asked.readAll().count('x'), 3);
    }

    void switchedOffDoesNothing()
    {
        World world;
        world.install(u"claude"_s);
        write(world.log(), claudeUser() + '\n');
        auto config = KSharedConfig::openConfig(world.root.path() + u"/rc"_s, KConfig::SimpleConfig);
        config->group(u"Agents"_s).writeEntry("ShowWork", false);
        AgentActivity activity({world.options(), config, world.root.path() + u"/usage"_s});
        activity.setUsageShown(true);
        QTest::qWait(100);
        QVERIFY(activity.sessions().isEmpty());
        QVERIFY(activity.usage().isEmpty());
        QVERIFY(!QFile::exists(world.root.path() + u"/usage"_s));
    }
};

QTEST_GUILESS_MAIN(AgentTest)

#include "agenttest.moc"
