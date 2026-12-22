// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "crashmonitor.h"

#include <KLocalizedContext>
#include <KLocalizedString>

#include <QDBusConnection>
#include <QGuiApplication>
#include <QIcon>
#include <QQmlContext>
#include <QQmlEngine>

using namespace Qt::StringLiterals;

int main(int argc, char **argv)
{
    QGuiApplication app(argc, argv);
    KLocalizedString::setApplicationDomain("@DISTRO_ID@-crashreport");
    app.setApplicationName(u"@DISTRO_ID@-crashreport"_s);
    app.setApplicationDisplayName(i18nc("@title application name", "Crash Reports"));
    app.setDesktopFileName(u"@DISTRO_ID@-crashreport"_s);
    app.setWindowIcon(QIcon::fromTheme(u"@DISTRO_ID@-crashreport"_s));
    // It waits in the background for crashes; closing the report window
    // does not end it.
    app.setQuitOnLastWindowClosed(false);

    // One monitor per session. A click on the notification can start the
    // program again through its desktop file; that second copy would show
    // every crash twice.
    if (!QDBusConnection::sessionBus().registerService(u"org.@DISTRO_ID@.CrashReport"_s)) {
        return 0;
    }

    QQmlEngine engine;
    engine.rootContext()->setContextObject(new KLocalizedContext(&engine));
    CrashMonitor monitor(&engine);
    qmlRegisterSingletonInstance("CrashReportPrivate", 1, 0, "Monitor", &monitor);
    return app.exec();
}
