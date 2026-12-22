// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "fileinstaller.h"
#include "quitwiring.h"

#include <KAboutData>
#include <KDBusService>
#include <KLocalizedContext>
#include <KLocalizedString>

#include <QApplication>
#include <QCommandLineParser>
#include <QIcon>
#include <QQmlComponent>
#include <QQmlContext>
#include <QQmlEngine>
#include <QTextStream>
#include <QUrl>
#include <memory>
#include <QtQml/qqmlextensionplugin.h>

Q_IMPORT_QML_PLUGIN(InstallerAppPlugin)

using namespace Qt::StringLiterals;

// @DISTRO_BRAND@ Store, installing a file (docs/features/install-file.md):
// "@DISTRO_ID@-install-file FILE" asks what to do with a .deb, an AppImage,
// a .flatpakref or .flatpak, an archive or a file made for other kinds of
// Linux, and does it once the user says so. With --describe it only prints
// what the file is (for tests).
int main(int argc, char **argv)
{
    qputenv("QT_QUICK_CONTROLS_STYLE", "org.@DISTRO_ID@.controls");
    QApplication app(argc, argv);
    KLocalizedString::setApplicationDomain("@DISTRO_ID@-store");

    KAboutData about(u"@DISTRO_ID@-install-file"_s,
                     i18nc("@title the application's full name", "@DISTRO_BRAND@ Store"),
                     u"@DISTRO_VERSION_NAME@ (@DISTRO_VERSION@)"_s,
                     i18nc("@info", "Install an app from a file"),
                     KAboutLicense::GPL_V3);
    about.setDesktopFileName(u"@DISTRO_ID@-install-file"_s);
    KAboutData::setApplicationData(about);
    QGuiApplication::setApplicationDisplayName(QString());
    QApplication::setWindowIcon(QIcon::fromTheme(u"@DISTRO_ID@-store"_s));

    QCommandLineParser parser;
    about.setupCommandLine(&parser);
    const QCommandLineOption describe(u"describe"_s, i18nc("@info:shell", "Print what the file is and quit"));
    parser.addOption(describe);
    const QCommandLineOption installNow(u"install"_s, i18nc("@info:shell", "Install without asking, print what happened and quit (for tests)"));
    parser.addOption(installNow);
    parser.addPositionalArgument(u"file"_s, i18nc("@info:shell", "The file to install"), u"file"_s);
    parser.process(app);
    about.processCommandLine(&parser);
    if (parser.positionalArguments().isEmpty()) {
        QTextStream(stderr) << "usage: @DISTRO_ID@-install-file FILE\n";
        return 2;
    }
    QString path = parser.positionalArguments().constFirst();
    if (path.startsWith(u"file:"_s)) {
        path = QUrl(path).toLocalFile();
    }

    // Each file gets its own window.
    KDBusService service(KDBusService::Multiple | KDBusService::NoExitOnFailure);

    FileInstaller installer(path);
    if (parser.isSet(describe)) {
        QObject::connect(&installer, &FileInstaller::ready, &app, [&installer] {
            QTextStream(stdout) << installer.describe() << "\nphase=" << int(installer.phase()) << " warning=" << installer.warning()
                                << "\ninstall=" << installer.installLabel() << " run=" << installer.runLabel() << " search=" << installer.searchLabel()
                                << "\nmessage=" << installer.message() << "\n";
            QCoreApplication::quit();
        });
        installer.start();
        return app.exec();
    }
    if (parser.isSet(installNow)) {
        // The question may wait for where the file comes from to be known.
        auto started = std::make_shared<bool>(false);
        QObject::connect(&installer, &FileInstaller::changed, &installer, [&installer, started] {
            if (!*started && installer.phase() == FileInstaller::Ask && !installer.isChecking()) {
                *started = true;
                installer.install();
            }
        });
        QObject::connect(&installer, &FileInstaller::finished, &app, [&installer, &app] {
            QTextStream(stdout) << "phase=" << int(installer.phase()) << " message=" << installer.message() << " details=" << installer.errorDetails() << "\n";
            app.exit(installer.phase() == FileInstaller::Done ? 0 : 1);
        });
        installer.start();
        return app.exec();
    }
    qmlRegisterSingletonInstance("InstallerPrivate", 1, 0, "Installer", &installer);

    QQmlEngine engine;
    engine.rootContext()->setContextObject(new KLocalizedContext(&engine));
    QQmlComponent component(&engine, u"InstallerApp"_s, u"Dialog"_s);
    QObject *root = component.create();
    if (!root) {
        qCritical("%s", qPrintable(component.errorString()));
        return 1;
    }

    quitWithTheWindow(app, installer);

    installer.start();
    const int result = app.exec();
    delete root;
    return result;
}
