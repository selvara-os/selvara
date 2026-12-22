/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include "desktoplayout.h"

#include <KSharedConfig>
#include <Solid/Device>

#include <QAbstractListModel>
#include <QFileSystemWatcher>
#include <QHash>
#include <QPoint>
#include <QTimer>
#include <QUrl>
#include <QVariantMap>

class KDirModel;

// The icons on the desktop (ADR-0221): the files of the user's Desktop folder,
// read through KIO's KDirModel, and the system places the user chose to see
// (Home, mounted disks and USB drives, the Trash). Each icon has a place in a
// grid of cells (DesktopLayout); the places are kept for each screen, by its
// name, in ~/.local/share/@DISTRO_ID@/desktop. The order of the rows means
// nothing: an icon is found by its id, and rows are only added, removed and
// changed, so an icon being dragged or renamed stays as it is while the folder
// changes around it.
class DesktopModel : public QAbstractListModel
{
    Q_OBJECT
    // The cells that fit on the screen, set by the desktop surface; nothing
    // is laid out while either is 0 (the surface has no size yet).
    Q_PROPERTY(int rows READ rows WRITE setRows NOTIFY rowsChanged)
    Q_PROPERTY(int columns READ columns WRITE setColumns NOTIFY columnsChanged)
    // The screen whose saved places are used.
    Q_PROPERTY(QString screenName READ screenName WRITE setScreenName NOTIFY screenNameChanged)
    // The user's choices (DesktopPrefs), bound by the desktop surface.
    Q_PROPERTY(bool showIcons READ showIcons WRITE setShowIcons NOTIFY showIconsChanged)
    Q_PROPERTY(bool showTrash READ showTrash WRITE setShowTrash NOTIFY showTrashChanged)
    Q_PROPERTY(bool showHome READ showHome WRITE setShowHome NOTIFY showHomeChanged)
    Q_PROPERTY(bool showDrives READ showDrives WRITE setShowDrives NOTIFY showDrivesChanged)
    Q_PROPERTY(QString sortBy READ sortBy WRITE setSortBy NOTIFY sortByChanged)
    Q_PROPERTY(bool trashEmpty READ trashEmpty NOTIFY trashEmptyChanged)
    // The Desktop folder.
    Q_PROPERTY(QUrl desktopUrl READ desktopUrl CONSTANT)

public:
    enum Roles {
        IdRole = Qt::UserRole + 1,
        NameRole,
        FileNameRole,
        IconNameRole,
        KindRole,
        ColumnRole,
        RowRole,
        UrlRole,
        ApplicationPathRole,
    };
    Q_ENUM(Roles)

    explicit DesktopModel(QObject *parent = nullptr);
    ~DesktopModel() override;

    int rowCount(const QModelIndex &parent = QModelIndex()) const override;
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;

    int rows() const;
    void setRows(int rows);
    int columns() const;
    void setColumns(int columns);
    QString screenName() const;
    void setScreenName(const QString &name);
    bool showIcons() const;
    void setShowIcons(bool show);
    bool showTrash() const;
    void setShowTrash(bool show);
    bool showHome() const;
    void setShowHome(bool show);
    bool showDrives() const;
    void setShowDrives(bool show);
    QString sortBy() const;
    void setSortBy(const QString &key);
    bool trashEmpty() const;
    QUrl desktopUrl() const;

    // Reads the Trash and the drives again, soon.
    Q_INVOKABLE void refresh();
    // "Sort by": forgets the places the icons were given and lays them out in
    // the order of sortBy.
    Q_INVOKABLE void arrange();
    // Opens the icons: a folder in Files, a file in its application. An
    // installed application is asked for with launchRequested.
    Q_INVOKABLE void open(const QStringList &ids);
    // The icon `anchor`, dragged together with `ids`, was let go on a cell.
    Q_INVOKABLE void move(const QString &anchor, const QStringList &ids, int column, int cellRow);
    // These files (addresses) are about to arrive in the Desktop folder under
    // their names, and are to be put at this cell, or as near as is free.
    Q_INVOKABLE void expectFiles(const QStringList &urls, int column, int cellRow);
    // The file of this icon is about to be renamed: it keeps its place.
    Q_INVOKABLE void expectRename(const QUrl &from, const QUrl &to);

    // One icon by its id, with the names of the roles as keys, and "isFile"
    // (a file of the Desktop folder, which can go to the Trash) and
    // "canRename". Empty when there is no such icon.
    Q_INVOKABLE QVariantMap entry(const QString &id) const;
    // Every id, in the order the icons are read on the screen.
    Q_INVOKABLE QStringList orderedIds() const;
    // The ids from one to the other in that order (Shift and a click).
    Q_INVOKABLE QStringList idsBetween(const QString &from, const QString &to) const;
    // The icon the arrow key `key` goes to, or "".
    Q_INVOKABLE QString neighbourOf(const QString &id, int key) const;
    // The first icon after `current` (itself included while more than one
    // letter is typed) whose name starts with `text`, as in Files.
    Q_INVOKABLE QString idStartingWith(const QString &text, const QString &current) const;
    Q_INVOKABLE QString idForUrl(const QUrl &url) const;
    // The addresses of those icons that are files of the Desktop folder.
    Q_INVOKABLE QStringList fileUrls(const QStringList &ids) const;
    Q_INVOKABLE int renameSelectionLength(const QString &id) const;

Q_SIGNALS:
    void rowsChanged();
    void columnsChanged();
    void screenNameChanged();
    void showIconsChanged();
    void showTrashChanged();
    void showHomeChanged();
    void showDrivesChanged();
    void sortByChanged();
    void trashEmptyChanged();
    // Icons came, went or changed.
    void entriesChanged();
    // A renamed file's icon has a new id.
    void idChanged(const QString &from, const QString &to);
    // An installed application is to be started, the way the Start menu
    // starts it.
    void launchRequested(const QString &applicationId, const QString &applicationPath);
    // Something could not be opened, in plain words.
    void failed(const QString &title, const QString &message);

private:
    struct Entry {
        DesktopLayout::Item item;
        QString fileName;
        QString iconName;
        QUrl url;
        // The installed application the entry is a link to ("app").
        QString applicationPath;
        QString applicationId;
        QPoint cell{-1, -1};
    };

    bool ready() const;
    void schedule();
    void reload();
    void updateTrash();
    QList<Entry> collect();
    QList<Entry> drives();
    QList<Entry> files() const;
    void watchDevice(const QString &udi);
    QHash<QString, QPoint> savedPlaces();
    void savePlaces(const QHash<QString, QPoint> &places);
    QHash<QString, QPoint> cells() const;
    int rowOf(const QString &id) const;
    void apply(const QList<Entry> &fresh);

    QList<Entry> m_entries;
    KDirModel *const m_files;
    bool m_listed = false;
    // Solid's interfaces live as long as a Device that refers to them.
    QHash<QString, Solid::Device> m_devices;
    QFileSystemWatcher m_trashWatcher;
    QTimer m_reloadTimer;
    // Forgets the files and renames that were expected and never came.
    QTimer m_expiryTimer;
    QHash<QString, QPoint> m_expected;
    // New id to old id.
    QHash<QString, QString> m_renames;
    KSharedConfig::Ptr m_places;
    QString m_screenName;
    QString m_sortBy;
    int m_rows = 0;
    int m_columns = 0;
    bool m_showIcons = true;
    bool m_showTrash = true;
    bool m_showHome = false;
    bool m_showDrives = false;
    bool m_trashEmpty = true;
};
