// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include <QObject>
#include <QString>

class QProcess;
class QTimer;

// Reads the stack of a crashed program from the core file that
// systemd-coredump kept: coredumpctl writes the core to a temporary file,
// gdb prints the backtraces from it with function names (the debug symbols
// installed on this computer, never debuginfod), and the temporary file is
// removed. Everything runs in child processes with a time limit, so a
// huge core or a stuck debugger can never block or crash the reporter.
// When any step is not possible the signal carries an empty trace and the
// caller keeps the trace systemd-coredump wrote into the journal.
class TraceCollector : public QObject
{
    Q_OBJECT

public:
    TraceCollector(const QString &executable, const QString &pid, const QString &timestamp, QObject *parent = nullptr);
    ~TraceCollector() override;

    void start();

Q_SIGNALS:
    // trace is empty when it could not be read.
    void finished(const QString &trace);

private:
    void dump();
    void debug();
    void finish(const QString &trace);
    void cleanUp();
    static QString extract(const QByteArray &output);

    QString m_executable;
    QString m_pid;
    QString m_timestamp;
    QString m_core;
    QProcess *m_process = nullptr;
    QTimer *m_limit = nullptr;
    bool m_done = false;
};
