// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include <QAbstractListModel>
#include <QFutureWatcher>
#include <QList>

// Installed packages with their licenses, read from the dpkg database and
// each package's /usr/share/doc/<package>/copyright file. Machine-readable
// copyright files (DEP-5) give the license names; for the others the
// entry points to the file.
class LicensesModel : public QAbstractListModel
{
    Q_OBJECT
    Q_PROPERTY(bool loading READ loading NOTIFY loadingChanged)

public:
    enum Roles {
        PackageRole = Qt::UserRole + 1,
        VersionRole,
        LicensesRole,
        CopyrightPathRole,
    };

    struct Entry {
        QString package;
        QString version;
        QStringList licenses;
        QString copyrightPath;
    };

    explicit LicensesModel(QObject *parent = nullptr);

    int rowCount(const QModelIndex &parent = {}) const override;
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;

    bool loading() const;
    void load();

    static QList<Entry> readInstalledPackages();
    static QStringList readLicenses(const QString &copyrightPath);

Q_SIGNALS:
    void loadingChanged();

private:
    QList<Entry> m_entries;
    QFutureWatcher<QList<Entry>> m_watcher;
    bool m_loading = false;
};
