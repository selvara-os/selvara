// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include "fileinstaller.h"

// What the friend of FileInstaller lets the tests do: put the dialog in a state
// that needs a service (PackageKit, Flathub) the test does not have.
class InstallerTestAccess
{
public:
    static void setInfo(FileInstaller &f, const FileInfo::Info &info, bool update = false)
    {
        f.m_info = info;
        f.m_title = info.title;
        f.m_update = update;
    }
    static void working(FileInstaller &f, int progress, bool cancellable)
    {
        f.m_progress = progress;
        f.m_canCancel = cancellable;
        f.setPhase(FileInstaller::Working);
    }
    static void ask(FileInstaller &f)
    {
        f.m_checking = false;
        f.m_canCancel = false;
        f.setPhase(FileInstaller::Ask);
    }
    static void fail(FileInstaller &f, const Failure &failure, const QString &what)
    {
        f.fail(failure, what);
    }
    static void succeed(FileInstaller &f, const QString &message, const QString &desktop = {})
    {
        f.succeed(message, desktop);
    }

    // Sets what the picture harness shows: the facts and cautions of a question.
    static void describe(FileInstaller &f, const QStringList &facts, const QString &warning, const QString &summary = {})
    {
        f.m_facts = facts;
        f.m_warning = warning;
        f.m_info.summary = summary;
    }
    static void setIcon(FileInstaller &f, const QString &source)
    {
        f.m_iconSource = source;
    }
    static void setOpen(FileInstaller &f, const QString &desktop)
    {
        f.m_openDesktop = desktop;
    }
    static void setChecking(FileInstaller &f, bool checking)
    {
        f.m_checking = checking;
    }
    static void setDetails(FileInstaller &f, const QString &details)
    {
        f.m_errorDetails = details;
    }
    static void changed(FileInstaller &f)
    {
        Q_EMIT f.changed();
    }
};
