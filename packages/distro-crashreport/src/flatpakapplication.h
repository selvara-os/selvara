// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include <QString>
#include <QVariantMap>

namespace FlatpakApplication
{
struct Details
{
    QString id;
    QString name;
    QString version;
    QString runtime;
    QString architecture;
    QString branch;
    QString installation;
    QString graphicsEnvironment;

    bool isFlatpak = false;
};

// Journal environment blocks can contain credentials and personal data. Only
// this small allowlist is ever copied into the user-reviewed crash report.
QVariantMap selectedEnvironment(const QByteArray &environment);
Details fromCoredump(const QString &executable, const QString &cgroup, const QByteArray &environment, const QString &installedApps);
Details fromFlatpakList(const QString &appId, const QString &installedApps, const QVariantMap &safeEnvironment);
}
