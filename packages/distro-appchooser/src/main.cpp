// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "appchooser.h"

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
    KLocalizedString::setApplicationDomain("@DISTRO_ID@-appchooser");
    app.setApplicationName(u"@DISTRO_ID@-appchooser"_s);
    app.setApplicationDisplayName(i18nc("@title application name", "Choose an App"));
    // The question is a window of the desktop, not an application of its own.
    app.setDesktopFileName(u"@DISTRO_ID@-appchooser"_s);
    app.setQuitOnLastWindowClosed(false);

    // The portal asks through this name; the bus starts the program for the
    // first question.
    if (!QDBusConnection::sessionBus().registerService(u"org.freedesktop.impl.portal.desktop.@DISTRO_ID@"_s)) {
        return 1;
    }

    QQmlEngine engine;
    engine.rootContext()->setContextObject(new KLocalizedContext(&engine));
    AppChooser chooser(&engine);
    qmlRegisterSingletonInstance("AppChooserPrivate", 1, 0, "Chooser", &chooser);
    return app.exec();
}
