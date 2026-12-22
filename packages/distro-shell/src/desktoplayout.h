/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <QCollator>
#include <QDateTime>
#include <QDir>
#include <QFileInfo>
#include <QHash>
#include <QList>
#include <QMimeDatabase>
#include <QPoint>
#include <QSet>
#include <QString>
#include <QStringList>

#include <algorithm>
#include <cstdlib>
#include <limits>

// The rules of the desktop's icons that need no running desktop: the order of
// "Sort by", the cell of every icon, what a drag moves, where the arrow keys
// go and which launchers are installed applications. A cell is a column,
// counted from the right edge of the screen (column 0 is the rightmost), and
// a row, counted from the top.
namespace DesktopLayout
{
// One icon, as far as sorting is concerned.
struct Item {
    QString id;
    QString name;
    // "home", "disk", "trash", "folder", "file" or "app".
    QString kind;
    // The file type in words ("PNG image").
    QString typeName;
    qint64 size = 0;
    QDateTime modified;
};

// The system places keep their end of every order: Home and the drives come
// first, the Trash last, and folders come before files, as in Files.
inline int group(const QString &kind)
{
    if (kind == QLatin1String("home")) {
        return 0;
    }
    if (kind == QLatin1String("disk")) {
        return 1;
    }
    if (kind == QLatin1String("folder")) {
        return 2;
    }
    if (kind == QLatin1String("trash")) {
        return 4;
    }
    return 3;
}

// The ids in the order of "name", "modified" (newest first), "type" or
// "size" (largest first); equal items follow their names.
inline QStringList sorted(QList<Item> items, const QString &sortBy, const QCollator &collator)
{
    const auto byName = [&collator](const Item &a, const Item &b) {
        const int order = collator.compare(a.name, b.name);
        return order != 0 ? order < 0 : a.id < b.id;
    };
    std::sort(items.begin(), items.end(), [&](const Item &a, const Item &b) {
        const int first = group(a.kind);
        const int second = group(b.kind);
        if (first != second) {
            return first < second;
        }
        if (sortBy == QLatin1String("modified") && a.modified != b.modified) {
            return a.modified > b.modified;
        }
        if (sortBy == QLatin1String("type")) {
            const int order = collator.compare(a.typeName, b.typeName);
            if (order != 0) {
                return order < 0;
            }
        }
        // A folder has no size of its own to sort by.
        if (sortBy == QLatin1String("size") && a.kind != QLatin1String("folder") && a.size != b.size) {
            return a.size > b.size;
        }
        return byName(a, b);
    });
    QStringList ids;
    ids.reserve(items.size());
    for (const Item &item : std::as_const(items)) {
        ids.append(item.id);
    }
    return ids;
}

inline quint64 cellKey(const QPoint &cell)
{
    return (quint64(quint32(cell.x())) << 32) | quint32(cell.y());
}

inline bool fits(const QPoint &cell, int columns, int rows)
{
    return cell.x() >= 0 && cell.x() < columns && cell.y() >= 0 && cell.y() < rows;
}

// The first free cell: down the rightmost column, then the next one to its
// left. A full grid goes on in columns past the left edge.
inline QPoint firstFree(const QSet<quint64> &taken, int rows)
{
    QPoint cell(0, 0);
    while (taken.contains(cellKey(cell))) {
        cell.ry() += 1;
        if (cell.y() >= std::max(1, rows)) {
            cell = QPoint(cell.x() + 1, 0);
        }
    }
    return cell;
}

// The free cell of the grid nearest to the wanted one, or the first free cell
// when the grid is full.
inline QPoint nearestFree(const QPoint &wanted, const QSet<quint64> &taken, int columns, int rows)
{
    QPoint best(-1, -1);
    qint64 bestDistance = std::numeric_limits<qint64>::max();
    for (int column = 0; column < columns; ++column) {
        for (int row = 0; row < rows; ++row) {
            const QPoint cell(column, row);
            if (taken.contains(cellKey(cell))) {
                continue;
            }
            const qint64 dx = column - wanted.x();
            const qint64 dy = row - wanted.y();
            const qint64 distance = dx * dx + dy * dy;
            if (distance < bestDistance) {
                bestDistance = distance;
                best = cell;
            }
        }
    }
    return best.x() >= 0 ? best : firstFree(taken, rows);
}

// Whether an icon is a system place. These keep fixed cells in the first
// column and cannot be dragged.
inline bool isSystemPlace(const QString &kind)
{
    return kind == QLatin1String("home") || kind == QLatin1String("disk") || kind == QLatin1String("trash");
}

// The fixed cells of the system places among `items`, given in the order of
// "Sort by": Home at the top of the first column and the drives below it, the
// Trash in its bottom cell. Files take the cells between them. A drive that
// finds no cell above the Trash is left out, to be placed like a file.
inline QHash<QString, QPoint> fixedCells(const QList<Item> &items, const QStringList &ordered, int rows)
{
    QHash<QString, QString> kinds;
    for (const Item &item : items) {
        kinds.insert(item.id, item.kind);
    }
    QHash<QString, QPoint> cells;
    const int bottom = std::max(1, rows) - 1;
    int top = 0;
    for (const QString &id : ordered) {
        const QString kind = kinds.value(id);
        if (kind == QLatin1String("trash")) {
            cells.insert(id, QPoint(0, bottom));
        } else if (isSystemPlace(kind) && top < bottom) {
            cells.insert(id, QPoint(0, top++));
        }
    }
    return cells;
}

// The cell of every icon, given in the order of "Sort by": a system place
// takes its fixed cell, an icon with a saved place that is on this grid and
// still free keeps it, every other one takes a free cell. `toSave` receives the ids whose cell is new and has to
// be kept: icons with no saved place. A saved place that does not fit now (a
// smaller resolution) is left saved, so the icon returns to it.
inline QHash<QString, QPoint> place(const QStringList &ordered, const QHash<QString, QPoint> &saved, int columns, int rows, QStringList *toSave = nullptr,
                                    const QHash<QString, QPoint> &fixed = {})
{
    QHash<QString, QPoint> cells;
    QSet<quint64> taken;
    for (auto it = fixed.cbegin(); it != fixed.cend(); ++it) {
        cells.insert(it.key(), it.value());
        taken.insert(cellKey(it.value()));
    }
    for (const QString &id : ordered) {
        if (cells.contains(id)) {
            continue;
        }
        const auto it = saved.constFind(id);
        if (it != saved.constEnd() && fits(it.value(), columns, rows) && !taken.contains(cellKey(it.value()))) {
            cells.insert(id, it.value());
            taken.insert(cellKey(it.value()));
        }
    }
    for (const QString &id : ordered) {
        if (cells.contains(id)) {
            continue;
        }
        const QPoint cell = firstFree(taken, rows);
        cells.insert(id, cell);
        taken.insert(cellKey(cell));
        if (toSave && !saved.contains(id) && fits(cell, columns, rows)) {
            toSave->append(id);
        }
    }
    return cells;
}

// The ids in the order they are read on the desktop: the rightmost column
// from the top, then the next one.
inline QStringList visualOrder(const QHash<QString, QPoint> &cells)
{
    QStringList ids = cells.keys();
    std::sort(ids.begin(), ids.end(), [&cells](const QString &a, const QString &b) {
        const QPoint first = cells.value(a);
        const QPoint second = cells.value(b);
        if (first.x() != second.x()) {
            return first.x() < second.x();
        }
        return first.y() != second.y() ? first.y() < second.y() : a < b;
    });
    return ids;
}

// What a drag of `ids` changes when the icon `anchor`, one of them, is let
// go on `target`: all of them keep their places relative to it. One icon let
// go on another swaps places with it; several take the nearest free cells.
// The icons in `fixed` never move: one let go on them takes the nearest free
// cell. Only the cells that change are returned.
inline QHash<QString, QPoint> moved(const QHash<QString, QPoint> &cells, const QStringList &ids, const QString &anchor, const QPoint &target, int columns,
                                    int rows, const QSet<QString> &fixed = {})
{
    QHash<QString, QPoint> changes;
    if (!cells.contains(anchor) || fixed.contains(anchor) || !fits(target, columns, rows)) {
        return changes;
    }
    const QPoint offset = target - cells.value(anchor);
    if (offset.isNull()) {
        return changes;
    }
    QStringList moving;
    for (const QString &id : visualOrder(cells)) {
        if (ids.contains(id) && !fixed.contains(id)) {
            moving.append(id);
        }
    }
    bool onFixed = false;
    for (const QString &id : fixed) {
        onFixed = onFixed || (cells.contains(id) && cells.value(id) == target);
    }
    if (moving.size() == 1) {
        if (onFixed) {
            QSet<quint64> taken;
            for (auto it = cells.cbegin(); it != cells.cend(); ++it) {
                if (it.key() != anchor) {
                    taken.insert(cellKey(it.value()));
                }
            }
            const QPoint cell = nearestFree(target, taken, columns, rows);
            if (cell != cells.value(anchor)) {
                changes.insert(anchor, cell);
            }
            return changes;
        }
        for (auto it = cells.cbegin(); it != cells.cend(); ++it) {
            if (it.key() != anchor && it.value() == target) {
                changes.insert(it.key(), cells.value(anchor));
            }
        }
        changes.insert(anchor, target);
        return changes;
    }
    QSet<quint64> taken;
    for (auto it = cells.cbegin(); it != cells.cend(); ++it) {
        if (!moving.contains(it.key())) {
            taken.insert(cellKey(it.value()));
        }
    }
    // The icon under the pointer first: it goes where it was let go.
    moving.removeAll(anchor);
    moving.prepend(anchor);
    for (const QString &id : std::as_const(moving)) {
        const QPoint wanted = cells.value(id) + offset;
        const QPoint cell = fits(wanted, columns, rows) && !taken.contains(cellKey(wanted)) ? wanted : nearestFree(wanted, taken, columns, rows);
        taken.insert(cellKey(cell));
        if (cell != cells.value(id)) {
            changes.insert(id, cell);
        }
    }
    return changes;
}

// As seen on the screen: Left goes to a higher column.
enum class Direction {
    Left,
    Right,
    Up,
    Down,
};

// The icon the arrow key goes to from `current`: the nearest one in that
// direction, the same row (or column) first, since icons may stand anywhere.
// Empty when there is none that way.
inline QString neighbour(const QHash<QString, QPoint> &cells, const QString &current, Direction direction)
{
    if (!cells.contains(current)) {
        return {};
    }
    const QPoint from = cells.value(current);
    QString best;
    qint64 bestScore = std::numeric_limits<qint64>::max();
    for (const QString &id : visualOrder(cells)) {
        if (id == current) {
            continue;
        }
        const QPoint to = cells.value(id);
        int along = 0;
        int across = 0;
        switch (direction) {
        case Direction::Left:
            along = to.x() - from.x();
            across = to.y() - from.y();
            break;
        case Direction::Right:
            along = from.x() - to.x();
            across = to.y() - from.y();
            break;
        case Direction::Up:
            along = from.y() - to.y();
            across = to.x() - from.x();
            break;
        case Direction::Down:
            along = to.y() - from.y();
            across = to.x() - from.x();
            break;
        }
        if (along <= 0) {
            continue;
        }
        const qint64 score = qint64(std::abs(across)) * 10000 + along;
        if (score < bestScore) {
            bestScore = score;
            best = id;
        }
    }
    return best;
}

// How much of a name is selected when renaming starts: all of a folder's, and
// a file's without its extension (".tar.gz" counts as one), as in Files.
inline int renameSelectionLength(const QString &fileName, bool isFolder)
{
    if (!isFolder) {
        const QString suffix = QMimeDatabase().suffixForFileName(fileName);
        if (!suffix.isEmpty() && suffix.size() + 1 < fileName.size()) {
            return int(fileName.size() - suffix.size() - 1);
        }
        const qsizetype dot = fileName.lastIndexOf(u'.');
        if (dot > 0) {
            return int(dot);
        }
    }
    return int(fileName.size());
}

// Whether the folder of `path` is one of `directories` or inside one.
inline bool isInside(const QString &path, const QStringList &directories)
{
    const QString folder = QFileInfo(path).dir().canonicalPath();
    if (folder.isEmpty()) {
        return false;
    }
    return std::any_of(directories.cbegin(), directories.cend(), [&folder](const QString &directory) {
        const QString canonical = QDir(directory).canonicalPath();
        return !canonical.isEmpty() && (folder == canonical || folder.startsWith(canonical + u'/'));
    });
}

// The installed application a desktop entry in ~/Desktop is a link to: the
// first step of the chain of links that lies in an applications folder
// (`applicationDirs`), which is what the Start menu itself launches. Empty
// for everything else: a file that is not a link, or a link to a desktop
// entry anywhere else. The chain is followed one step at a time because the
// entries Flatpak exports are links that leave those folders again.
inline QString installedApplication(const QString &path, const QStringList &applicationDirs)
{
    const QString ending = QStringLiteral(".desktop");
    QString current = path;
    for (int step = 0; step < 16; ++step) {
        const QFileInfo info(current);
        if (!info.isSymLink()) {
            break;
        }
        current = QDir::cleanPath(info.symLinkTarget());
        if (current.endsWith(ending) && isInside(current, applicationDirs)) {
            return QFileInfo(current).isFile() ? current : QString();
        }
    }
    return {};
}

// The desktop file id of an entry in an applications folder: its path below
// that folder, "/" written as "-" (the XDG Desktop Entry specification).
inline QString desktopFileId(const QString &applicationPath, const QStringList &applicationDirs)
{
    for (const QString &directory : applicationDirs) {
        const QString prefix = QDir::cleanPath(directory) + u'/';
        if (applicationPath.startsWith(prefix)) {
            QString id = applicationPath.mid(prefix.size());
            return id.replace(u'/', u'-');
        }
    }
    return QFileInfo(applicationPath).fileName();
}
}
