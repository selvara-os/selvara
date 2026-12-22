// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "safegraphics.h"
#include "welcomebackend.h"
#include "whatsnewbackend.h"

#include <KLocalizedContext>
#include <KLocalizedString>

#include <QApplication>
#include <QCommandLineParser>
#include <QQmlComponent>
#include <QQmlContext>
#include <QQuickWindow>

#include <cstdio>

using namespace Qt::StringLiterals;

int main(int argc, char **argv)
{
    // Widgets for the file dialogs of the embedded settings modules.
    // The system's own controls (switches, sliders, buttons), as in
    // Settings.
    qputenv("QT_QUICK_CONTROLS_STYLE", "org.@DISTRO_ID@.controls");
    // Welcome is never brought back by the X11 session manager: it opens
    // at login on its own, only while it was never finished.
    QCoreApplication::setAttribute(Qt::AA_DisableSessionManager);
    QApplication app(argc, argv);
    KLocalizedString::setApplicationDomain("@DISTRO_ID@-welcome");
    app.setApplicationName(u"@DISTRO_ID@-welcome"_s);
    app.setApplicationDisplayName(i18nc("@title:window", "Welcome to @DISTRO_NAME@"));
    app.setDesktopFileName(u"@DISTRO_ID@-welcome"_s);
    app.setWindowIcon(QIcon::fromTheme(u"@DISTRO_ID@-welcome"_s));

    QCommandLineParser parser;
    const QCommandLineOption firstRun(u"first-run"_s, i18nc("@info:shell", "Run only if the Welcome app was never finished."));
    parser.addOption(firstRun);
    // Opens at a given page, as Settings or the tour may ask.
    const QCommandLineOption pageOption(u"page"_s, i18nc("@info:shell", "Open at this page (1 is the first)."), u"number"_s);
    parser.addOption(pageOption);
    // For the tests: the ids of the pages the app really builds.
    const QCommandLineOption listPages(u"list-pages"_s, i18nc("@info:shell", "Print the id of every page, one per line, and exit."));
    parser.addOption(listPages);
    // The "What's new" screen: at login only when an update changed the
    // version and the user has not seen it, or at once from Settings.
    const QCommandLineOption whatsNewLogin(u"whats-new-login"_s, i18nc("@info:shell", "Show what is new, once, at the first login after an update."));
    parser.addOption(whatsNewLogin);
    const QCommandLineOption whatsNew(u"whats-new"_s, i18nc("@info:shell", "Show what is new in this version."));
    parser.addOption(whatsNew);
    // For the tests: another release notes file.
    const QCommandLineOption notesFile(u"notes-file"_s, i18nc("@info:shell", "Read the release notes from this file."), u"file"_s, WhatsNewBackend::defaultNotesFile());
    parser.addOption(notesFile);
    parser.addHelpOption();
    parser.process(app);

    // The repair session of a Safe Graphics start is not the place for a
    // welcome: both login screens wait for the next normal start.
    if ((parser.isSet(firstRun) || parser.isSet(whatsNewLogin)) && SafeGraphics::active()) {
        return 0;
    }

    if (parser.isSet(whatsNewLogin) || parser.isSet(whatsNew)) {
        if (parser.isSet(whatsNewLogin) && !WhatsNewBackend::dueAtLogin(parser.value(notesFile))) {
            return 0;
        }
        WhatsNewBackend news(parser.value(notesFile));
        if (!news.valid()) {
            return 0;
        }
        QQmlEngine newsEngine;
        newsEngine.rootContext()->setContextObject(new KLocalizedContext(&newsEngine));
        qmlRegisterSingletonInstance("WelcomePrivate", 1, 0, "News", &news);
        QQmlComponent newsComponent(&newsEngine, u"Welcome"_s, u"WhatsNew"_s);
        std::unique_ptr<QObject> newsWindow(newsComponent.create());
        if (!newsWindow) {
            qCritical("%s", qPrintable(newsComponent.errorString()));
            return 0;
        }
        return app.exec();
    }

    if (parser.isSet(firstRun)) {
        WelcomeBackend::applyTerminalFallback();
        if (WelcomeBackend::finished()) {
            return 0;
        }
    }

    // One engine for the app and the settings modules it embeds.
    auto engine = std::make_shared<QQmlEngine>();
    engine->rootContext()->setContextObject(new KLocalizedContext(engine.get()));
    WelcomeBackend backend(engine);
    qmlRegisterSingletonInstance("WelcomePrivate", 1, 0, "Backend", &backend);

    QQmlComponent component(engine.get(), u"Welcome"_s, u"Main"_s);
    std::unique_ptr<QObject> window(component.create());
    if (!window) {
        qCritical("%s", qPrintable(component.errorString()));
        return 1;
    }
    if (parser.isSet(listPages)) {
        QVariant ids;
        QMetaObject::invokeMethod(window.get(), "pageIds", Q_RETURN_ARG(QVariant, ids));
        for (const QString &id : ids.toStringList()) {
            fprintf(stdout, "%s\n", qPrintable(id));
        }
        return 0;
    }
    if (parser.isSet(pageOption)) {
        QMetaObject::invokeMethod(window.get(), "goTo", Q_ARG(QVariant, parser.value(pageOption).toInt() - 1));
    }
    return app.exec();
}
