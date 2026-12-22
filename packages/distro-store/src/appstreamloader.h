// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include <QList>
#include <QString>
#include <QStringList>
#include <QUrl>

// What the Store keeps of an AppStream component: plain values, made in a
// worker thread and turned into apps in the main one.
struct ComponentData {
    QString id;
    QString name;
    QString summary;
    // Rich text for the app page (paragraphs and lists).
    QString description;
    // A local file (as a URL) or an icon name of the theme.
    QString icon;
    // The address of the picture when the catalog only knows where it is
    // on the internet (Flathub's metadata mostly does this): the Store
    // downloads it into its own cache when the tile is shown.
    QString remoteIcon;
    QString developer;
    // The licence in SPDX terms, as the catalog has it.
    QString license;
    QUrl homepage;
    QStringList screenshots;
    QStringList keywords;
    QStringList categories;
    QString version;
    QString desktopId;
    QString packageName;
    // The catalog it comes from: "debian-trixie-main" and the like for
    // Debian, the remote's name for Flatpak.
    QString origin;
    // Flatpak: "app/ID/ARCH/BRANCH".
    QString flatpakRef;
};

namespace AppStreamLoader
{
// The catalog of the operating system: Debian's (downloaded with the
// lists of apt) and the metadata of what is installed.
QList<ComponentData> loadSystem(QString *error);
// The catalog of a Flatpak remote, from its local copy.
QList<ComponentData> loadRemote(const QString &appstreamDir, const QString &remote, QString *error);
}
