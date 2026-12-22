// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "layershellwindow.h"
#include "quicklookbackend.h"
#include "quicklookservice.h"

#include <KAboutData>
#include <KLocalizedContext>
#include <KLocalizedString>

#include <QApplication>
#include <QCommandLineParser>
#include <QDBusConnection>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QIcon>
#include <QQmlApplicationEngine>
#include <QQmlContext>

#include <cstdio>

int main(int argc, char *argv[])
{
    QuickLookBackend::skipDecoderProbe("QT_FFMPEG_DECODING_HW_DEVICE_TYPES", "cuda,vaapi,vdpau,vulkan");
    QuickLookBackend::skipDecoderProbe("QT_FFMPEG_ENCODING_HW_DEVICE_TYPES", ",");
    QApplication app(argc, argv);
    KLocalizedString::setApplicationDomain(TRANSLATION_DOMAIN);

    KAboutData about(QStringLiteral(APP_ID), i18nc("@title the app's full name", "@DISTRO_BRAND@ Quick Look"), QStringLiteral(APP_VERSION),
                     i18nc("@info", "Look at a file without opening it"), KAboutLicense::GPL_V3);
    about.setDesktopFileName(QStringLiteral(APP_ID));
    KAboutData::setApplicationData(about);
    QGuiApplication::setApplicationDisplayName(QString());

    QCommandLineParser parser;
    about.setupCommandLine(&parser);
    parser.addPositionalArgument(QStringLiteral("file"), i18nc("@info:shell", "File or folder to show"));
    // Files writes the paths it shows in its own order, one per line.
    parser.addOption(QCommandLineOption(QStringLiteral("list-from-stdin"), i18nc("@info:shell", "Read the files to move through from standard input")));
    // Files in list view: the up and down keys move between files too.
    parser.addOption(QCommandLineOption(QStringLiteral("vertical"), i18nc("@info:shell", "Also move with the up and down keys")));
    // The selected icon's place on the screen, so the panel grows out of it
    // and shrinks back into it (x,y,width,height).
    parser.addOption(QCommandLineOption(QStringLiteral("origin"), i18nc("@info:shell", "The selected icon's place on the screen"), QStringLiteral("rectangle")));
    // Started by D-Bus: stays running between two looks (item 12).
    const QCommandLineOption serviceOption(QStringLiteral("service"), i18nc("@info:shell", "Wait for Files to ask for a look, and stay ready between looks"));
    parser.addOption(serviceOption);
    parser.process(app);
    about.processCommandLine(&parser);
    const bool resident = parser.isSet(serviceOption);
    if (!resident && parser.positionalArguments().isEmpty()) {
        return 1;
    }

    auto *backend = new QuickLookBackend(&app);
    auto *service = new QuickLookService(backend, resident, &app);
    if (resident) {
        QDBusConnection bus = QDBusConnection::sessionBus();
        if (!bus.registerObject(QStringLiteral("/QuickLook"), service, QDBusConnection::ExportScriptableSlots | QDBusConnection::ExportScriptableSignals)
            || !bus.registerService(QStringLiteral("org.@DISTRO_ID@.QuickLook"))) {
            // Another Quick Look already answers.
            return 0;
        }
    } else {
        // Started as a program: Files reads each file shown on standard
        // output to select it.
        QObject::connect(backend, &QuickLookBackend::selected, &app, [](const QString &path) {
            std::fprintf(stdout, "select\t%s\n", path.toUtf8().constData());
            std::fflush(stdout);
        });
    }

    LayerShellWindow layerWindow;
    QQmlApplicationEngine engine;
    engine.rootContext()->setContextObject(new KLocalizedContext(&engine));
    engine.rootContext()->setContextProperty(QStringLiteral("quickLook"), backend);
    engine.rootContext()->setContextProperty(QStringLiteral("lookService"), service);
    engine.rootContext()->setContextProperty(QStringLiteral("panelLayer"), &layerWindow);
    engine.addImageProvider(QStringLiteral("quicklook"), new QuickLookImageProvider(backend));
    engine.loadFromModule("QuickLook", "Main");
    if (engine.rootObjects().isEmpty()) {
        return 1;
    }

    if (!resident) {
        QStringList files;
        if (parser.isSet(QStringLiteral("list-from-stdin"))) {
            QFile in;
            in.open(stdin, QIODevice::ReadOnly);
            files = QString::fromUtf8(in.readAll()).split(QLatin1Char('\n'), Qt::SkipEmptyParts);
        }
        QRect origin;
        const QStringList parts = parser.value(QStringLiteral("origin")).split(QLatin1Char(','));
        if (parts.size() == 4) {
            origin = QRect(parts.at(0).toInt(), parts.at(1).toInt(), parts.at(2).toInt(), parts.at(3).toInt());
        }
        service->showAt(files, parser.positionalArguments().constFirst(), origin, parser.isSet(QStringLiteral("vertical")));
    }
    return app.exec();
}
