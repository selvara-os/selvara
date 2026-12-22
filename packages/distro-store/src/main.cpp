// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "app.h"
#include "applist.h"
#include "catalog.h"

#include <KAboutData>
#include <KDBusService>
#include <KLocalizedContext>
#include <KLocalizedString>

#include <QApplication>
#include <QCommandLineParser>
#include <QIcon>
#include <QNetworkInformation>
#include <QQmlComponent>
#include <QQmlContext>
#include <QQmlEngine>
#include <QQuickWindow>
#include <QTimer>
#include <QtQml/qqmlextensionplugin.h>

Q_IMPORT_QML_PLUGIN(StoreAppPlugin)

using namespace Qt::StringLiterals;

namespace
{
// "appstream://org.example.App" (Search, links) or a bare id. QUrl would
// lower-case the host, and AppStream ids are case-sensitive.
QString appIdFromArgument(const QString &argument)
{
    QString id = argument.trimmed();
    for (const QString &prefix : {u"appstream://"_s, u"appstream:"_s}) {
        if (id.startsWith(prefix, Qt::CaseInsensitive)) {
            id = id.mid(prefix.size());
            break;
        }
    }
    while (id.endsWith(u'/')) {
        id.chop(1);
    }
    return id;
}
}

// @DISTRO_BRAND@ Store (ADR-0370): apps from Flathub, Debian and
// @DISTRO_NAME@ in one window. "@DISTRO_ID@-store appstream://ID" opens an
// app's page, "--updates" the updates; a second launch hands them to the
// window already open.
int main(int argc, char **argv)
{
    qputenv("QT_QUICK_CONTROLS_STYLE", "org.@DISTRO_ID@.controls");
    QApplication app(argc, argv);
    KLocalizedString::setApplicationDomain("@DISTRO_ID@-store");

    KAboutData about(u"@DISTRO_ID@-store"_s,
                     i18nc("@title the application's full name", "@DISTRO_BRAND@ Store"),
                     u"@DISTRO_VERSION_NAME@ (@DISTRO_VERSION@)"_s,
                     i18nc("@info", "Find, install and update apps"),
                     KAboutLicense::GPL_V3);
    about.setDesktopFileName(u"@DISTRO_ID@-store"_s);
    KAboutData::setApplicationData(about);
    // Qt appends " - <display name>" to every window title on Wayland; the
    // title is the document alone (ADR-0453). About, menus and the Quit
    // entry take the full name from KAboutData.
    QGuiApplication::setApplicationDisplayName(QString());
    QApplication::setWindowIcon(QIcon::fromTheme(u"@DISTRO_ID@-store"_s));

    QCommandLineParser parser;
    about.setupCommandLine(&parser);
    const QCommandLineOption updatesOption(u"updates"_s, i18nc("@info:shell", "Show the updates"));
    parser.addOption(updatesOption);
    const QCommandLineOption searchOption(u"search"_s, i18nc("@info:shell", "Search for an app"), u"words"_s);
    parser.addOption(searchOption);
    parser.addPositionalArgument(u"app"_s, i18nc("@info:shell", "The app to show, as appstream://ID"), u"[app]"_s);
    parser.process(app);
    about.processCommandLine(&parser);

    KDBusService service(KDBusService::Unique);

    // Whether the computer is online, from NetworkManager: errors say "not
    // connected" only when that is true.
    QNetworkInformation::loadBackendByFeatures(QNetworkInformation::Feature::Reachability);

    Catalog catalog;
    qmlRegisterSingletonInstance("StorePrivate", 1, 0, "Store", &catalog);
    qmlRegisterType<AppList>("StorePrivate", 1, 0, "AppList");
    qmlRegisterUncreatableType<App>("StorePrivate", 1, 0, "App", u"Apps come from the catalog"_s);

    QQmlEngine engine;
    engine.rootContext()->setContextObject(new KLocalizedContext(&engine));
    QQmlComponent component(&engine, u"StoreApp"_s, u"Main"_s);
    QObject *root = component.create();
    if (!root) {
        qCritical("%s", qPrintable(component.errorString()));
        return 1;
    }
    auto window = qobject_cast<QQuickWindow *>(root);

    auto handle = [&catalog, root](const QStringList &arguments, bool updates, const QString &search) {
        if (updates) {
            QMetaObject::invokeMethod(root, "showUpdates");
        }
        if (!search.isEmpty()) {
            QMetaObject::invokeMethod(root, "showSearch", Q_ARG(QVariant, search));
        }
        for (const QString &argument : arguments) {
            const QString id = appIdFromArgument(argument);
            if (!id.isEmpty()) {
                catalog.showApp(id);
            }
        }
    };
    handle(parser.positionalArguments(), parser.isSet(updatesOption), parser.value(searchOption));

    // Closed while something installs: the window goes, the work ends,
    // then the Store quits. Nothing stays behind afterwards.
    QApplication::setQuitOnLastWindowClosed(false);
    QTimer waitForWork;
    waitForWork.setInterval(500);
    QObject::connect(&waitForWork, &QTimer::timeout, &app, [&catalog] {
        if (!catalog.isWorking()) {
            QCoreApplication::quit();
        }
    });
    QObject::connect(&app, &QGuiApplication::lastWindowClosed, &app, [&catalog, &waitForWork] {
        if (catalog.isWorking()) {
            waitForWork.start();
        } else {
            QCoreApplication::quit();
        }
    });

    QObject::connect(&service, &KDBusService::activateRequested, &app, [&updatesOption, &searchOption, &waitForWork, handle, window](const QStringList &arguments) {
        waitForWork.stop();
        QCommandLineParser second;
        second.addOption(updatesOption);
        second.addOption(searchOption);
        second.addPositionalArgument(u"app"_s, QString());
        second.parse(arguments);
        handle(second.positionalArguments(), second.isSet(updatesOption), second.value(searchOption));
        if (window) {
            window->show();
            window->raise();
            window->requestActivate();
        }
    });

    catalog.start();
    const int result = app.exec();
    delete root;
    return result;
}
