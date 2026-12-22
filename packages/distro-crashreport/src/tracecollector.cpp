// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "tracecollector.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QProcess>
#include <QProcessEnvironment>
#include <QRegularExpression>
#include <QStandardPaths>
#include <QStorageInfo>
#include <QTimer>

using namespace Qt::StringLiterals;

namespace
{
constexpr int dumpLimitMs = 60'000;
constexpr int debugLimitMs = 120'000;
// An uncompressed core of an ordinary desktop program is a few hundred
// megabytes; below this much free space on the disk it is not tried.
constexpr qint64 minimumFreeBytes = 2LL * 1024 * 1024 * 1024;

QString cacheDirectory()
{
    return QStandardPaths::writableLocation(QStandardPaths::CacheLocation) + u"/cores"_s;
}

// No network, whatever the user's environment says: debuginfod would ask
// a server for symbols.
QProcessEnvironment quietEnvironment()
{
    QProcessEnvironment environment = QProcessEnvironment::systemEnvironment();
    environment.remove(u"DEBUGINFOD_URLS"_s);
    environment.insert(u"LC_ALL"_s, u"C.UTF-8"_s);
    return environment;
}
}

TraceCollector::TraceCollector(const QString &executable, const QString &pid, const QString &timestamp, QObject *parent)
    : QObject(parent)
    , m_executable(executable)
    , m_pid(pid)
    , m_timestamp(timestamp)
{
}

TraceCollector::~TraceCollector()
{
    if (m_process) {
        m_process->disconnect(this);
        m_process->kill();
        m_process->waitForFinished(2000);
    }
    cleanUp();
}

void TraceCollector::start()
{
    // Programs of a sandbox (Flatpak) and deleted programs are not on this
    // system's file tree: the journal's trace is all there is.
    const QFileInfo program(m_executable);
    const bool known = program.isAbsolute() && program.isFile() && !m_executable.startsWith(u"/app/"_s) && !m_executable.endsWith(u" (deleted)"_s);
    if (!known || m_pid.isEmpty() || m_timestamp.isEmpty() || QStandardPaths::findExecutable(u"gdb"_s).isEmpty()
        || QStandardPaths::findExecutable(u"coredumpctl"_s).isEmpty()) {
        QTimer::singleShot(0, this, [this] { finish({}); });
        return;
    }

    QDir().mkpath(cacheDirectory());
    // A leftover from an earlier run that was killed.
    const QStringList stale = QDir(cacheDirectory()).entryList(QDir::Files);
    for (const QString &name : stale) {
        QFile::remove(cacheDirectory() + u'/' + name);
    }
    if (QStorageInfo(cacheDirectory()).bytesAvailable() < minimumFreeBytes) {
        QTimer::singleShot(0, this, [this] { finish({}); });
        return;
    }
    m_core = cacheDirectory() + u"/core-"_s + m_pid;
    dump();
}

void TraceCollector::dump()
{
    m_process = new QProcess(this);
    m_process->setProcessEnvironment(quietEnvironment());
    m_process->setProcessChannelMode(QProcess::SeparateChannels);
    connect(m_process, &QProcess::errorOccurred, this, [this](QProcess::ProcessError error) {
        if (error == QProcess::FailedToStart) {
            finish({});
        }
    });
    connect(m_process, &QProcess::finished, this, [this](int code, QProcess::ExitStatus status) {
        if (status != QProcess::NormalExit || code != 0 || !QFileInfo(m_core).size()) {
            finish({});
            return;
        }
        m_process->deleteLater();
        m_process = nullptr;
        debug();
    });
    m_limit = new QTimer(this);
    m_limit->setSingleShot(true);
    connect(m_limit, &QTimer::timeout, this, [this] {
        if (m_process) {
            m_process->kill();
        }
    });
    m_limit->start(dumpLimitMs);
    m_process->start(u"coredumpctl"_s,
                     {u"dump"_s, u"--quiet"_s, u"--no-pager"_s, u"--output="_s + m_core, u"COREDUMP_PID="_s + m_pid, u"COREDUMP_TIMESTAMP="_s + m_timestamp});
}

void TraceCollector::debug()
{
    m_process = new QProcess(this);
    m_process->setProcessEnvironment(quietEnvironment());
    m_process->setProcessChannelMode(QProcess::SeparateChannels);
    connect(m_process, &QProcess::errorOccurred, this, [this](QProcess::ProcessError error) {
        if (error == QProcess::FailedToStart) {
            finish({});
        }
    });
    connect(m_process, &QProcess::finished, this, [this](int, QProcess::ExitStatus status) {
        finish(status == QProcess::NormalExit ? extract(m_process->readAllStandardOutput()) : QString());
    });
    m_limit->start(debugLimitMs);
    // The crashing thread first (gdb selects it), then the others, short.
    // No init files, no auto-loaded scripts, no debuginfod, no arguments of
    // the frames (they can hold the user's data).
    m_process->start(u"gdb"_s,
                     {u"--batch"_s,
                      u"--nx"_s,
                      u"--quiet"_s,
                      u"-iex"_s, u"set debuginfod enabled off"_s,
                      u"-iex"_s, u"set auto-load no"_s,
                      u"-iex"_s, u"set pagination off"_s,
                      u"-iex"_s, u"set confirm off"_s,
                      u"-iex"_s, u"set style enabled off"_s,
                      u"-iex"_s, u"set print frame-arguments none"_s,
                      u"-iex"_s, u"set print thread-events off"_s,
                      u"-ex"_s, u"echo Crashing thread:\\n"_s,
                      u"-ex"_s, u"bt 60"_s,
                      u"-ex"_s, u"echo \\nOther threads:\\n"_s,
                      u"-ex"_s, u"thread apply all bt 12"_s,
                      m_executable,
                      m_core});
}

// Keeps the backtrace lines and thread headings; gdb's warnings about
// missing files, its banner and the frame it prints when the core is
// loaded are noise.
QString TraceCollector::extract(const QByteArray &output)
{
    static const QRegularExpression keep(u"^(#\\d+ |Thread \\d+ |Crashing thread:|Other threads:)"_s);
    QString text;
    bool started = false;
    bool any = false;
    for (const QString &line : QString::fromUtf8(output).split(u'\n')) {
        if (line.startsWith(u"Program terminated"_s)) {
            text += line + u'\n';
        }
        started = started || line.startsWith(u"Crashing thread:"_s);
        if (started && (line.isEmpty() || keep.match(line).hasMatch())) {
            text += line + u'\n';
            any = any || line.startsWith(u'#');
        }
    }
    return any ? text.trimmed() + u'\n' : QString();
}

void TraceCollector::finish(const QString &trace)
{
    if (m_done) {
        return;
    }
    m_done = true;
    if (m_limit) {
        m_limit->stop();
    }
    if (m_process) {
        m_process->disconnect(this);
        m_process->kill();
        m_process->waitForFinished(2000);
        m_process->deleteLater();
        m_process = nullptr;
    }
    cleanUp();
    Q_EMIT finished(trace);
}

void TraceCollector::cleanUp()
{
    if (!m_core.isEmpty()) {
        QFile::remove(m_core);
    }
}
