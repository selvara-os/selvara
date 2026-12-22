/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <KConfigWatcher>
#include <KSharedConfig>
#include <QObject>
#include <QString>

// What the user chose for the desktop: [Desktop] of @DISTRO_ID@rc, read by
// the desktop's icons and its menu, and written by the menu and by Settings
// > Wallpaper. A change from either side reaches the shell at once.
class DesktopPrefs : public QObject
{
    Q_OBJECT
    // The icons of the desktop, on or off (ShowIcons, on).
    Q_PROPERTY(bool showIcons READ showIcons WRITE setShowIcons NOTIFY showIconsChanged)
    // The system places shown among them: the Trash (ShowTrash, on), the
    // home folder (ShowHome, off) and mounted disks and USB drives
    // (ShowDrives, off).
    Q_PROPERTY(bool showTrash READ showTrash WRITE setShowTrash NOTIFY showTrashChanged)
    Q_PROPERTY(bool showHome READ showHome WRITE setShowHome NOTIFY showHomeChanged)
    Q_PROPERTY(bool showDrives READ showDrives WRITE setShowDrives NOTIFY showDrivesChanged)
    // "small", "medium" (default) or "large" (IconSize).
    Q_PROPERTY(QString iconSize READ iconSize WRITE setIconSize NOTIFY iconSizeChanged)
    // The side of the screen the icons start from: "right" (default) or
    // "left" (Alignment).
    Q_PROPERTY(QString alignment READ alignment WRITE setAlignment NOTIFY alignmentChanged)
    // "name" (default), "modified", "type" or "size" (SortBy).
    Q_PROPERTY(QString sortBy READ sortBy WRITE setSortBy NOTIFY sortByChanged)

public:
    // configName is for the tests; the shell uses @DISTRO_ID@rc.
    explicit DesktopPrefs(QObject *parent = nullptr, const QString &configName = QString());

    bool showIcons() const;
    bool showTrash() const;
    bool showHome() const;
    bool showDrives() const;
    QString iconSize() const;
    QString sortBy() const;
    QString alignment() const;

    void setShowIcons(bool show);
    void setShowTrash(bool show);
    void setShowHome(bool show);
    void setShowDrives(bool show);
    void setIconSize(const QString &size);
    void setSortBy(const QString &key);
    void setAlignment(const QString &side);

    // "Sort by" chosen in the menu: stores the key and asks the icons to be
    // put in that order, also when the key is the one already chosen.
    Q_INVOKABLE void arrange(const QString &key);

Q_SIGNALS:
    void showIconsChanged();
    void showTrashChanged();
    void showHomeChanged();
    void showDrivesChanged();
    void iconSizeChanged();
    void sortByChanged();
    void alignmentChanged();
    // The icons are to be put in order again, by sortBy.
    void arrangeRequested();

private:
    void write(const char *key, const QVariant &value);

    KSharedConfig::Ptr m_config;
    KConfigWatcher::Ptr m_watcher;
};
