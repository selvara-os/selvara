/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <QHash>
#include <QObject>
#include <QSet>

// Which applications KWin has found not responding (Canopy Beta 1).
//
// Source: KWin pings an application's window when it is activated or asked to
// close, and sets Window::unresponsive (KWin 6.3.6: the property and its
// unresponsiveChanged signal are in libkwin; the "Not Responding" shading of
// the frozenapp effect uses it) when the ping goes unanswered. The Wayland
// protocols the shell is granted do not carry it, so a small KWin script
// (data/kwin/@DISTRO_ID@-unresponsive) relays each change to this object over
// D-Bus. An application nobody has activated or asked to close since it froze
// has not been pinged: it is then not marked, and the window says nothing
// about it rather than guess.
class UnresponsiveWindows : public QObject
{
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "org.@DISTRO_ID@.Shell.Unresponsive")

public:
    explicit UnresponsiveWindows(QObject *parent = nullptr);

    // Takes /Unresponsive on the session bus and loads the KWin script.
    void start();

    Q_INVOKABLE bool isUnresponsive(int pid) const;
    // For tests and pictures: the same call the script makes.
    Q_INVOKABLE void report(const QString &windowId, int pid, bool unresponsive);

public Q_SLOTS:
    // Called by the KWin script, once per window and change.
    Q_SCRIPTABLE void set(const QString &windowId, int pid, bool unresponsive);

Q_SIGNALS:
    void changed();

private:
    QHash<QString, int> m_windows; // the unresponsive windows, by id, with their process
};
