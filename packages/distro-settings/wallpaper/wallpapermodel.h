// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include <QAbstractListModel>
#include <QSortFilterProxyModel>
#include <QUrl>

// The wallpapers to choose from: every KDE wallpaper package in the
// wallpapers data directories (light images in contents/images, dark ones
// in contents/images_dark) and the user's own photos. Each belongs to a
// folder: KPlugin.Category of its metadata.json (none: the system's own).
class WallpaperModel : public QAbstractListModel
{
    Q_OBJECT

public:
    enum Roles {
        PathRole = Qt::UserRole + 1,
        NameRole,
        LightThumbnailRole,
        DarkThumbnailRole,
        HasDarkRole,
        UserRole,
        CategoryRole,
        PrefersDarkRole,
    };

    struct Entry {
        QString path;
        QString name;
        QUrl light;
        QUrl dark;
        bool user = false;
        QString category;
        bool prefersDark = false;
    };

    // The folders in the order they are shown, with their translated names.
    struct Category {
        QString id;
        QString name;
    };

    explicit WallpaperModel(QObject *parent = nullptr);

    int rowCount(const QModelIndex &parent = {}) const override;
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;

    void reload(const QStringList &userImages);
    bool contains(const QString &path) const;
    // The folders that hold at least one wallpaper.
    QList<Category> categories() const;

    // The smallest image of a package variant directory, for thumbnails.
    static QUrl smallestImage(const QString &directory);

private:
    QList<Entry> m_entries;
};

// The wallpapers of one folder, in name order; those that look best in one
// theme go first when it is the current one and last otherwise.
class WallpaperFolderModel : public QSortFilterProxyModel
{
    Q_OBJECT
    Q_PROPERTY(bool dark READ dark WRITE setDark NOTIFY darkChanged)

public:
    WallpaperFolderModel(WallpaperModel *source, const QString &category, QObject *parent);

    bool dark() const;
    void setDark(bool dark);

Q_SIGNALS:
    void darkChanged();

protected:
    bool filterAcceptsRow(int row, const QModelIndex &parent) const override;
    bool lessThan(const QModelIndex &left, const QModelIndex &right) const override;

private:
    QString m_category;
    bool m_dark = false;
};
