// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include <QList>
#include <QObject>
#include <QString>
#include <QStringList>

#include <functional>

#include "failure.h"

typedef struct _GCancellable GCancellable;

// Flatpak through libflatpak. Every function here blocks: the catalog
// calls them from worker threads. Each call opens its own installations,
// so no libflatpak object is shared between threads.
namespace Flatpak
{
struct Remote {
    QString name;
    QString title;
    bool user = false;
    // The local copy of the remote's catalog (may not exist yet).
    QString appstreamDir;
    // When that copy was last downloaded; invalid when never.
    qint64 appstreamAge = -1;
};

struct InstalledApp {
    QString id;
    QString ref;
    QString origin;
    QString name;
    QString summary;
    QString license;
    QString version;
    qint64 installedSize = 0;
    bool user = false;
};

struct Update {
    QString id;
    QString ref;
    QString origin;
    bool app = true;
    bool user = false;
};

struct Snapshot {
    QList<Remote> remotes;
    QList<InstalledApp> installed;
    QString error;
};

QString defaultArch();

// Remotes and installed apps of the system installation and the user's.
Snapshot snapshot();

// Downloads the remote's catalog (network).
bool refreshCatalog(const QString &remote, bool user, Failure *failure);

// Installed refs with a newer version on their remote (network).
QList<Update> updates(Failure *failure);

// Download and installed size of a ref on a remote (network).
bool remoteSize(const QString &remote, const QString &ref, qint64 *download, qint64 *installed, Failure *failure);

// Opens an installed app.
bool launch(const QString &ref, bool user, Failure *failure);

enum class Operation {
    Install,
    Remove,
    Update,
    // Adds the graphics extensions that installed apps lack (ref empty).
    RepairGraphics,
};

struct Task {
    Operation operation;
    QString remote;
    QString ref;
    bool user = false;
};

// Runs the tasks as one transaction (dependencies included), reporting
// the progress from 0 to 100 and the ref being worked on. cancellable
// (thread-safe) stops it from another thread.
// Installs what a .flatpakref or a .flatpak file describes, for this user,
// and adds the source the file names. The same progress and failure as run().
bool installFile(const QString &path, bool bundle, const std::function<void(int progress, const QString &ref)> &onProgress, GCancellable *cancellable, Failure *failure);

// The words of a .flatpakref that the user should see before it installs:
// the app's id, a title, and the web address it comes from.
struct RefFile {
    QString id;
    QString title;
    QString url;
    QString branch;
    bool valid = false;
};
RefFile readRefFile(const QString &path);

// Like `flatpak install` and `flatpak update`: related refs and the
// extensions that match the machine (Nvidia driver, 32-bit graphics) come
// with every install and update; RepairGraphics adds them for apps that
// are already installed.
bool run(const QList<Task> &tasks, const std::function<void(int progress, const QString &ref)> &onProgress, GCancellable *cancellable, Failure *failure);
}
