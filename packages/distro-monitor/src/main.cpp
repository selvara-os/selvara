// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "backend.h"

#include <KAboutData>
#include <KDBusService>
#include <KLocalizedContext>
#include <KLocalizedString>
#include <KWindowSystem>

#include <QApplication>
#include <QCommandLineParser>
#include <QIcon>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickWindow>

using namespace Qt::StringLiterals;

int main(int argc, char *argv[])
{
    QApplication app(argc, argv);
    KLocalizedString::setApplicationDomain(TRANSLATION_DOMAIN);

    KAboutData about(QStringLiteral(APP_ID),
                     i18nc("@title the app's full name", "@DISTRO_BRAND@ Activity Monitor"),
                     QStringLiteral(APP_VERSION),
                     i18nc("@info", "See what is running and how busy the computer is"),
                     KAboutLicense::GPL_V3);
    about.setDesktopFileName(QStringLiteral(APP_ID));
    // The single instance's name on the message bus: org.<id>.<app id>.
    about.setOrganizationDomain("@DISTRO_ID@.org");
    KAboutData::setApplicationData(about);
    QGuiApplication::setApplicationDisplayName(QString());
    QApplication::setWindowIcon(QIcon::fromTheme(QStringLiteral(APP_ID)));

    QCommandLineParser parser;
    about.setupCommandLine(&parser);
    const QCommandLineOption page(u"page"_s, i18nc("@info:shell", "Page to open"), u"name"_s);
    parser.addOption(page);
    parser.process(app);
    about.processCommandLine(&parser);

    // Opening it again (the keyboard shortcut) brings the window forward.
    KDBusService single(KDBusService::Unique);

    Monitor::Backend backend;
    if (parser.isSet(page)) {
        backend.setPage(parser.value(page));
    }
    QQmlApplicationEngine engine;
    engine.rootContext()->setContextObject(new KLocalizedContext(&engine));
    engine.rootContext()->setContextProperty(u"backend"_s, &backend);
    engine.loadFromModule("ActivityMonitor", "Main");
    auto window = engine.rootObjects().isEmpty() ? nullptr : qobject_cast<QQuickWindow *>(engine.rootObjects().first());
    if (!window) {
        return 1;
    }
    backend.setWindow(window);
    QObject::connect(&single, &KDBusService::activateRequested, window, [window] {
        KWindowSystem::updateStartupId(window);
        if (window->visibility() == QWindow::Minimized) {
            window->showNormal();
        }
        window->show();
        KWindowSystem::activateWindow(window);
    });
    return app.exec();
}
