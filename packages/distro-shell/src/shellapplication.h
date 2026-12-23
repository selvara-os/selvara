/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <KIconLoader>
#include <QApplication>
#include <QEvent>
#include <QThread>

// KIconLoader::global() is one loader per thread (KF6 6.13), and every one
// of them answers a change of the icon theme by rewriting KIconTheme's and
// Qt's process-wide data, without a lock. KRunner's runners live in threads
// of their own and look icons up there, so a change of theme made two
// threads reload at once and corrupted the heap (seen at the first login
// after an update). Only the main thread reloads: the shell draws its search
// results from icon names, on the main thread.
class ShellApplication : public QApplication
{
public:
    using QApplication::QApplication;

    bool notify(QObject *receiver, QEvent *event) override
    {
        if (event->type() == QEvent::MetaCall && QThread::currentThread() != thread() && qobject_cast<KIconLoader *>(receiver)) {
            return true;
        }
        return QApplication::notify(receiver, event);
    }
};
