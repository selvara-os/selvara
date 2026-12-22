// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "editorwindow.h"

#include <KAboutData>
#include <KLocalizedString>

#include <QApplication>
#include <QCommandLineParser>
#include <QDir>
#include <QUrl>

int main(int argc, char *argv[])
{
    QApplication app(argc, argv);
    KLocalizedString::setApplicationDomain(TRANSLATION_DOMAIN);

    KAboutData about(QStringLiteral(APP_ID),
                     i18nc("@title the app's full name", "@DISTRO_BRAND@ Text Editor"),
                     QStringLiteral(APP_VERSION),
                     i18nc("@info", "Plain text and code, saved as you type"),
                     KAboutLicense::GPL_V3);
    about.setDesktopFileName(QStringLiteral(APP_ID));
    KAboutData::setApplicationData(about);
    // Qt appends " - <display name>" to every window title on Wayland; the
    // title is the document alone (ADR-0453). About, menus and the Quit
    // entry take the full name from KAboutData.
    QGuiApplication::setApplicationDisplayName(QString());
    QApplication::setWindowIcon(QIcon::fromTheme(QStringLiteral("@DISTRO_ID@-text-editor")));

    QCommandLineParser parser;
    about.setupCommandLine(&parser);
    parser.addPositionalArgument(QStringLiteral("files"), i18nc("@info:shell", "Files to open"), QStringLiteral("[files…]"));
    parser.process(app);
    about.processCommandLine(&parser);

    EditorWindow window;
    window.restoreDrafts();
    QList<QUrl> urls;
    for (const QString &arg : parser.positionalArguments()) {
        urls.append(QUrl::fromUserInput(arg, QDir::currentPath(), QUrl::AssumeLocalFile));
    }
    window.openUrls(urls);
    if (window.tabCount() == 0) {
        window.newTab();
    }
    window.show();
    return app.exec();
}
