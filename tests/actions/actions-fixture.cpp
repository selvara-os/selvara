/*
    SPDX-FileCopyrightText: 2026 Davide
    SPDX-License-Identifier: GPL-3.0-or-later
*/

// Stands in for the shell on the session bus: the real registry of the
// shell on /Actions of org.<id>.Shell, filled from a catalogue directory,
// so Settings can be started and photographed without a compositor.
//
//   actions-fixture CATALOGUE_DIR CONFIG_FILE
#include "actionregistry.h"

#include <KLocalizedString>
#include <KSharedConfig>

#include <QDBusConnection>
#include <QGuiApplication>

int main(int argc, char **argv)
{
    QGuiApplication app(argc, argv);
    if (argc < 3) {
        qCritical("usage: actions-fixture CATALOGUE_DIR CONFIG_FILE");
        return 2;
    }
    KLocalizedString::setApplicationDomain(DISTRO_ID "-shell");
    ActionRegistry registry({QString::fromLocal8Bit(argv[1])}, KSharedConfig::openConfig(QString::fromLocal8Bit(argv[2])));
    registry.exportOnBus();
    if (!QDBusConnection::sessionBus().registerService(QStringLiteral("org." DISTRO_ID ".Shell"))) {
        qCritical("cannot own the shell's name");
        return 1;
    }
    return app.exec();
}
