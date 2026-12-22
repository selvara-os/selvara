// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include "fileinstaller.h"

#include <QGuiApplication>
#include <QObject>
#include <QTimer>

// The program ends when its window goes (Done, Close, Cancel, the title bar's
// button): closed while the work goes on, the window leaves, the work ends,
// then the program quits; nothing stays behind. Shared by the program and
// its test.
inline void quitWithTheWindow(QGuiApplication &app, FileInstaller &installer)
{
    QGuiApplication::setQuitOnLastWindowClosed(false);
    auto *waitForWork = new QTimer(&app);
    waitForWork->setInterval(500);
    QObject::connect(waitForWork, &QTimer::timeout, &app, [&installer] {
        if (installer.phase() != FileInstaller::Working) {
            QCoreApplication::quit();
        }
    });
    QObject::connect(&app, &QGuiApplication::lastWindowClosed, &app, [&installer, waitForWork] {
        if (installer.phase() == FileInstaller::Working) {
            waitForWork->start();
        } else {
            QCoreApplication::quit();
        }
    });
}
