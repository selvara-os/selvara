// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "helpercrash.h"

#include <QFileInfo>
#include <QStringList>

namespace
{
const QStringList helpers{
    QStringLiteral("WebKitWebProcess"),
    QStringLiteral("WebKitNetworkProcess"),
    QStringLiteral("WebKitGPUProcess"),
    QStringLiteral("QtWebEngineProcess"),
};

// Frames that only show up while a process shuts down. systemd-coredump
// writes the symbols as they are in the library, mangled (_ZN3WTF7RunLoop9
// TimerBaseD2Ev is WTF::RunLoop::TimerBase::~TimerBase()); a trace read
// with function names by gdb has them readable. D0, D1 and D2 are the
// destructor variants.
const QStringList teardownFrames{
    QStringLiteral("RunLoop9TimerBaseD"),
    QStringLiteral("TimerBase::~TimerBase"),
    QStringLiteral("7RunLoopD"),
    QStringLiteral("RunLoop::~RunLoop"),
    QStringLiteral("__run_exit_handlers"),
    QStringLiteral("__cxa_finalize"),
};
}

bool HelperCrash::isTeardown(const QString &executable, const QString &message)
{
    if (!helpers.contains(QFileInfo(executable).fileName())) {
        return false;
    }
    for (const QString &frame : teardownFrames) {
        if (message.contains(frame)) {
            return true;
        }
    }
    return false;
}
