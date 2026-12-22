/*
    SPDX-FileCopyrightText: 2026 Davide
    SPDX-License-Identifier: GPL-3.0-or-later
*/

// Runs a QML file the way the shell does (KDE's i18n functions in the
// context, the shell's translation domain), for the tests and the pictures
// of the Actions menu: Qt's own qml tool has no i18n.
//
//   qml-host FILE.qml [ARGUMENT...]
#include <KLocalizedQmlContext>
#include <KLocalizedString>

#include <QGuiApplication>
#include <QQmlApplicationEngine>
#include <QQuickStyle>

int main(int argc, char **argv)
{
    QQuickStyle::setStyle(QStringLiteral("org." DISTRO_ID ".controls"));
    QGuiApplication app(argc, argv);
    if (argc < 2) {
        qCritical("usage: qml-host FILE.qml [ARGUMENT...]");
        return 2;
    }
    KLocalizedString::setApplicationDomain(DISTRO_ID "-shell");
    QQmlApplicationEngine engine;
    KLocalization::setupLocalizedContext(&engine);
    QObject::connect(&engine, &QQmlApplicationEngine::objectCreationFailed, &app, [] {
        QCoreApplication::exit(3);
    });
    engine.load(QUrl::fromLocalFile(QString::fromLocal8Bit(argv[1])));
    return app.exec();
}
