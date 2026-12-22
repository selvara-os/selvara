// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include <QHash>
#include <QObject>
#include <QPointer>
#include <QStringList>

#include <functional>

#include "failure.h"

namespace PackageKit
{
class Transaction;
}

// Debian's apps and ours, through the PackageKit service: what is
// installed, installing and removing, the updates waiting, and the
// details of one app. Every call answers once, through its callback.
class PackageKitBackend : public QObject
{
    Q_OBJECT

public:
    using Done = std::function<void(bool ok, const Failure &failure)>;
    using Progress = std::function<void(int percent, bool cancellable)>;

    struct Installed {
        // Name to identifier ("name;version;arch;data").
        QHash<QString, QString> ids;
    };
    struct Update {
        QString id;
        QString name;
        QString summary;
        QString version;
    };
    struct Details {
        QString id;
        qint64 size = -1;
        QString license;
    };

    explicit PackageKitBackend(QObject *parent = nullptr);

    // Whether the service answers at all.
    bool available() const;

    void installed(const std::function<void(const Installed &, const Failure &)> &done);
    // Downloads the lists of what Debian and @DISTRO_NAME@ offer (network).
    void refresh(const Done &done);
    void install(const QString &name, const Progress &progress, const Done &done);
    void remove(const QString &id, const Progress &progress, const Done &done);
    // Installs a file the user opened (a .deb), after the system asks for
    // the password; what it needs comes from the sources.
    void installFile(const QString &path, const Progress &progress, const Done &done);
    // Whether the sources offer this exact version of an app: the sign that
    // a downloaded file is the one the system already trusts.
    void offered(const QString &name, const QString &version, const std::function<void(bool offered, const Failure &)> &done);
    void updates(const std::function<void(const QList<Update> &, const Failure &)> &done);
    void update(const QStringList &ids, const Progress &progress, const Done &done);
    // The newest version on offer, or the installed one.
    void details(const QString &name, const std::function<void(const Details &, const Failure &)> &done);
    void cancel(const QString &name);

    // Where an identifier comes from: Debian or @DISTRO_NAME@.
    static bool isOurs(const QString &id);

private:
    void watch(PackageKit::Transaction *transaction, const Progress &progress, const Done &done, const QString &name = {});

    QHash<QString, QPointer<PackageKit::Transaction>> m_running;
};
