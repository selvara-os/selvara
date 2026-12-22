// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "imageprovider.h"
#include "previewbackend.h"

#include <KAboutData>
#include <KLocalizedContext>
#include <KLocalizedString>

#include <QApplication>
#include <QCommandLineParser>
#include <QDBusConnection>
#include <QDir>
#include <QIcon>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QUrl>

int main(int argc, char *argv[])
{
    QApplication app(argc, argv);
    KLocalizedString::setApplicationDomain(TRANSLATION_DOMAIN);

    KAboutData about(QStringLiteral(APP_ID),
                     i18nc("@title the app's full name", "@DISTRO_BRAND@ Preview"),
                     QStringLiteral(APP_VERSION),
                     i18nc("@info", "View and edit images and PDFs"),
                     KAboutLicense::GPL_V3);
    about.setDesktopFileName(QStringLiteral(APP_ID));
    KAboutData::setApplicationData(about);
    // Qt appends " - <display name>" to every window title on Wayland; the
    // title is the document alone (ADR-0453). About, menus and the Quit
    // entry take the full name from KAboutData.
    QGuiApplication::setApplicationDisplayName(QString());
    QApplication::setWindowIcon(QIcon::fromTheme(QStringLiteral("@DISTRO_ID@-preview")));

    QCommandLineParser parser;
    about.setupCommandLine(&parser);
    parser.addPositionalArgument(QStringLiteral("file"), i18nc("@info:shell", "Image or PDF to open"), QStringLiteral("[file]"));
    // Opened by the space bar in Files: the space bar closes it again
    // (docs/beta1-spec.md 13.2, ADR-0368).
    const QCommandLineOption quickLook(QStringLiteral("quick-look"), i18nc("@info:shell", "Close with the space bar, as opened from Files"));
    parser.addOption(quickLook);
    parser.process(app);
    about.processCommandLine(&parser);

    auto *backend = new PreviewBackend(&app);
    QQmlApplicationEngine engine;
    engine.rootContext()->setContextObject(new KLocalizedContext(&engine));
    engine.rootContext()->setContextProperty(QStringLiteral("preview"), backend);
    engine.rootContext()->setContextProperty(QStringLiteral("quickLook"), parser.isSet(quickLook));
    engine.addImageProvider(QStringLiteral("preview"), new PreviewImageProvider(backend));
    engine.loadFromModule("Preview", "Main");
    if (engine.rootObjects().isEmpty()) {
        return 1;
    }
    if (!parser.positionalArguments().isEmpty()) {
        backend->open(QUrl::fromUserInput(parser.positionalArguments().constFirst(), QDir::currentPath(), QUrl::AssumeLocalFile));
    }
    return app.exec();
}
