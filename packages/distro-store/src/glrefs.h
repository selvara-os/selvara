// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include <QList>
#include <QHash>
#include <QSet>
#include <QString>
#include <QStringList>

// Which graphics extensions an installed Flatpak app needs, decided from
// plain strings so it can be tested without libflatpak. The extensions are
// org.freedesktop.Platform.GL.* (64-bit) and GL32.* (32-bit, for Steam and
// games), plus the one that matches the Nvidia driver the machine runs.
namespace GlRefs
{
// A ref that libflatpak lists as related to an app or a runtime.
struct Candidate {
    // "runtime/org.freedesktop.Platform.GL32.default/x86_64/25.08"
    QString ref;
    // What libflatpak decided on its own (autodownload and driver match).
    bool shouldDownload = false;
};

// "620.70.06" (as in /sys/module/nvidia/version) -> "nvidia-620-70-06".
// Empty when the text is not a driver version.
QString nvidiaExtensionSuffix(const QString &moduleVersion);

// The name part of "runtime/NAME/ARCH/BRANCH" (also "app/..."); empty when
// the ref has not four parts.
QString refName(const QString &ref);
QString refBranch(const QString &ref);

// The runtime an app uses ("org.freedesktop.Platform/x86_64/25.08") from
// the app's metadata; empty when it names none.
QString runtimeOfMetadata(const QByteArray &metadata);

// Whether the app runs 32-bit code that needs the 32-bit graphics
// extensions (Steam, many games).
bool wantsGl32(const QByteArray &metadata);

// Of the related refs, the graphics extensions to add: the ones libflatpak
// marks for download, the 32-bit default one when the app wants 32-bit, and
// the ones that match the running Nvidia driver. Refs already installed
// are left out; one ref per extension name (the runtime's own branch wins).
QStringList refsToAdd(const QList<Candidate> &candidates,
                      const QString &runtimeBranch,
                      bool wants32,
                      const QString &nvidiaSuffix,
                      const QSet<QString> &installed);

// The Nvidia refs of a driver, for when the remote lists them by name only.
// Their branch is always "1.4".
QStringList nvidiaRefs(const QString &arch, const QString &nvidiaSuffix, bool wants32);
}
