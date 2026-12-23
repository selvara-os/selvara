// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "wallpapermodel.h"

#include <KLazyLocalizedString>
#include <KLocalizedString>
#include <KPluginMetaData>

#include <QDir>
#include <QFileInfo>
#include <QRegularExpression>
#include <QStandardPaths>

#include <algorithm>
#include <limits>

using namespace Qt::StringLiterals;

namespace
{
const QString userCategory = u"user"_s;

// The folders in display order. Wallpapers with an unknown folder go into
// the first one.
struct Folder {
    QString id;
    KLazyLocalizedString name;
};

const QList<Folder> &folders()
{
    static const QList<Folder> list = {
        {u"selvara"_s, kli18nc("@title:group wallpaper folder", "@DISTRO_NAME@")},
        {u"landscapes"_s, kli18nc("@title:group wallpaper folder", "Landscapes")},
        {u"forests"_s, kli18nc("@title:group wallpaper folder", "Forests")},
        {u"folds"_s, kli18nc("@title:group wallpaper folder", "Folds")},
        {u"ribbons"_s, kli18nc("@title:group wallpaper folder", "Ribbons")},
    };
    return list;
}

// Names that are translated here; the other wallpapers carry their Italian
// name in their metadata.json (Name[it]).
QString translatedName(const QString &name)
{
    static const QHash<QString, KLazyLocalizedString> names = {
        {u"Arcs"_s, kli18nc("@item wallpaper name", "Arcs")},
        {u"Fern"_s, kli18nc("@item wallpaper name", "Fern")},
        {u"Hills"_s, kli18nc("@item wallpaper name", "Hills")},
        {u"Leaves"_s, kli18nc("@item wallpaper name", "Leaves")},
        {u"Pebbles"_s, kli18nc("@item wallpaper name", "Pebbles")},
        {u"Rings"_s, kli18nc("@item wallpaper name", "Rings")},
        {u"Rosette"_s, kli18nc("@item wallpaper name", "Rosette")},
        {u"Fold Graphite"_s, kli18nc("@item wallpaper name", "Fold Graphite")},
        {u"Fold Blue"_s, kli18nc("@item wallpaper name", "Fold Blue")},
        {u"Fold Green"_s, kli18nc("@item wallpaper name", "Fold Green")},
        {u"Fold Orange"_s, kli18nc("@item wallpaper name", "Fold Orange")},
        {u"Fold Purple"_s, kli18nc("@item wallpaper name", "Fold Purple")},
    };
    const auto it = names.constFind(name);
    return it == names.constEnd() ? name : it->toString();
}
}

WallpaperModel::WallpaperModel(QObject *parent)
    : QAbstractListModel(parent)
{
}

int WallpaperModel::rowCount(const QModelIndex &parent) const
{
    return parent.isValid() ? 0 : int(m_entries.size());
}

QVariant WallpaperModel::data(const QModelIndex &index, int role) const
{
    if (!checkIndex(index, CheckIndexOption::IndexIsValid)) {
        return {};
    }
    const Entry &entry = m_entries.at(index.row());
    switch (role) {
    case Qt::DisplayRole:
    case NameRole:
        return entry.name;
    case PathRole:
        return entry.path;
    case LightThumbnailRole:
        return entry.light;
    case DarkThumbnailRole:
        return entry.dark.isEmpty() ? entry.light : entry.dark;
    case HasDarkRole:
        return !entry.dark.isEmpty();
    case UserRole:
        return entry.user;
    case CategoryRole:
        return entry.category;
    case PrefersDarkRole:
        return entry.prefersDark;
    }
    return {};
}

QHash<int, QByteArray> WallpaperModel::roleNames() const
{
    return {
        {PathRole, "path"},
        {NameRole, "name"},
        {LightThumbnailRole, "lightThumbnail"},
        {DarkThumbnailRole, "darkThumbnail"},
        {HasDarkRole, "hasDark"},
        {UserRole, "userImage"},
        {CategoryRole, "category"},
        {PrefersDarkRole, "prefersDark"},
    };
}

QUrl WallpaperModel::smallestImage(const QString &directory)
{
    static const QRegularExpression sizeName(u"^(\\d+)x(\\d+)\\.(png|jpg|jpeg|webp)$"_s);
    QString best;
    qint64 bestArea = std::numeric_limits<qint64>::max();
    const auto entries = QDir(directory).entryList(QDir::Files, QDir::Name);
    for (const QString &entry : entries) {
        const auto match = sizeName.match(entry);
        if (!match.hasMatch()) {
            continue;
        }
        const qint64 area = match.captured(1).toLongLong() * match.captured(2).toLongLong();
        if (area < bestArea) {
            bestArea = area;
            best = directory + u'/' + entry;
        }
    }
    return best.isEmpty() ? QUrl() : QUrl::fromLocalFile(best);
}

void WallpaperModel::reload(const QStringList &userImages)
{
    QList<Entry> entries;
    QStringList seen;
    const auto roots = QStandardPaths::locateAll(QStandardPaths::GenericDataLocation, u"wallpapers"_s, QStandardPaths::LocateDirectory);
    for (const QString &root : roots) {
        const auto packages = QDir(root).entryInfoList(QDir::Dirs | QDir::NoDotAndDotDot, QDir::Name);
        for (const QFileInfo &package : packages) {
            if (seen.contains(package.fileName())) {
                continue;
            }
            const QUrl light = smallestImage(package.absoluteFilePath() + u"/contents/images"_s);
            if (light.isEmpty()) {
                continue;
            }
            seen.append(package.fileName());
            const auto metadata = KPluginMetaData::fromJsonFile(package.absoluteFilePath() + u"/metadata.json"_s);
            const QString name = metadata.name().isEmpty() ? package.fileName() : translatedName(metadata.name());
            QString category = metadata.category();
            const bool known = std::any_of(folders().cbegin(), folders().cend(), [&category](const Folder &folder) {
                return folder.id == category;
            });
            if (!known) {
                category = folders().first().id;
            }
            entries.append({package.absoluteFilePath(),
                            name,
                            light,
                            smallestImage(package.absoluteFilePath() + u"/contents/images_dark"_s),
                            false,
                            category,
                            metadata.value(u"X-PreferredTheme"_s) == u"dark"_s});
        }
    }
    std::stable_sort(entries.begin(), entries.end(), [](const Entry &a, const Entry &b) {
        return a.name.localeAwareCompare(b.name) < 0;
    });
    for (const QString &image : userImages) {
        if (QFileInfo(image).isFile()) {
            entries.append({image, QFileInfo(image).completeBaseName(), QUrl::fromLocalFile(image), {}, true, userCategory, false});
        }
    }

    beginResetModel();
    m_entries = entries;
    endResetModel();
}

bool WallpaperModel::contains(const QString &path) const
{
    return std::any_of(m_entries.cbegin(), m_entries.cend(), [&path](const Entry &entry) {
        return entry.path == path;
    });
}

QList<WallpaperModel::Category> WallpaperModel::categories() const
{
    QList<Category> result;
    for (const Folder &folder : folders()) {
        if (std::any_of(m_entries.cbegin(), m_entries.cend(), [&folder](const Entry &entry) {
                return entry.category == folder.id;
            })) {
            result.append({folder.id, folder.name.toString()});
        }
    }
    if (std::any_of(m_entries.cbegin(), m_entries.cend(), [](const Entry &entry) {
            return entry.user;
        })) {
        result.append({userCategory, i18nc("@title:group wallpaper folder", "Your photos")});
    }
    return result;
}

WallpaperFolderModel::WallpaperFolderModel(WallpaperModel *source, const QString &category, QObject *parent)
    : QSortFilterProxyModel(parent)
    , m_category(category)
{
    setSourceModel(source);
    setSortRole(WallpaperModel::NameRole);
    sort(0);
}

bool WallpaperFolderModel::dark() const
{
    return m_dark;
}

void WallpaperFolderModel::setDark(bool dark)
{
    if (dark != m_dark) {
        m_dark = dark;
        invalidate();
        Q_EMIT darkChanged();
    }
}

bool WallpaperFolderModel::filterAcceptsRow(int row, const QModelIndex &parent) const
{
    return sourceModel()->index(row, 0, parent).data(WallpaperModel::CategoryRole).toString() == m_category;
}

bool WallpaperFolderModel::lessThan(const QModelIndex &left, const QModelIndex &right) const
{
    const bool leftDark = left.data(WallpaperModel::PrefersDarkRole).toBool();
    const bool rightDark = right.data(WallpaperModel::PrefersDarkRole).toBool();
    if (leftDark != rightDark) {
        // The one that looks best in dark: first in dark, last in light.
        return m_dark ? leftDark : rightDark;
    }
    return left.data(WallpaperModel::NameRole).toString().localeAwareCompare(right.data(WallpaperModel::NameRole).toString()) < 0;
}
