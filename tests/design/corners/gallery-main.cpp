// SPDX-FileCopyrightText: 2026 Davide
// SPDX-License-Identifier: GPL-3.0-or-later
//
// Opens the corner gallery (Gallery.qml) on one panel, for the corner check.
// Usage: corner-gallery Gallery.qml PANEL

#include <QApplication>
#include <QQmlApplicationEngine>
#include <QUrl>

int main(int argc, char *argv[])
{
    // A QApplication, as in Settings: KDE's desktop style draws with the
    // widget style.
    QApplication app(argc, argv);
    if (argc < 3) {
        qCritical("usage: corner-gallery FILE PANEL");
        return 2;
    }
    QQmlApplicationEngine engine;
    engine.setInitialProperties({{QStringLiteral("panel"), QString::fromLocal8Bit(argv[2])}});
    engine.load(QUrl::fromLocalFile(QString::fromLocal8Bit(argv[1])));
    if (engine.rootObjects().isEmpty()) {
        return 2;
    }
    return app.exec();
}
