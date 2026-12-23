// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "backend.h"

#include <KAboutData>
#include <KLocalizedContext>
#include <KLocalizedString>

#include <QApplication>
#include <QCommandLineParser>
#include <QIcon>
#include <QQmlApplicationEngine>
#include <QQmlContext>

int main(int argc, char *argv[])
{
    QApplication app(argc, argv);
    KLocalizedString::setApplicationDomain(TRANSLATION_DOMAIN);

    KAboutData about(QStringLiteral(APP_ID),
                     i18nc("@title the app's full name", "@DISTRO_BRAND@ Migration Assistant"),
                     QStringLiteral(APP_VERSION),
                     i18nc("@info", "Bring your files, browser data, Wi-Fi networks and apps from another system on this computer"),
                     KAboutLicense::GPL_V3);
    about.setDesktopFileName(QStringLiteral(APP_ID));
    KAboutData::setApplicationData(about);
    QGuiApplication::setApplicationDisplayName(QString());
    QApplication::setWindowIcon(QIcon::fromTheme(QStringLiteral("@DISTRO_ID@-migration")));

    QCommandLineParser parser;
    about.setupCommandLine(&parser);
    const QCommandLineOption look(QStringLiteral("look"), i18nc("@info:shell", "Look for other systems at once"));
    parser.addOption(look);
    parser.process(app);
    about.processCommandLine(&parser);

    Migration::Backend backend;
    QQmlApplicationEngine engine;
    engine.rootContext()->setContextObject(new KLocalizedContext(&engine));
    engine.rootContext()->setContextProperty(QStringLiteral("backend"), &backend);
    engine.rootContext()->setContextProperty(QStringLiteral("lookAtOnce"), parser.isSet(look));
    engine.loadFromModule("Migration", "Main");
    if (engine.rootObjects().isEmpty()) {
        return 1;
    }
    return app.exec();
}
