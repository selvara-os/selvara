/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include "gpuchoice.h"

#include <QAbstractListModel>
#include <QHash>
#include <QList>
#include <QStringList>
#include <QUrl>

// Installed applications for the launcher and Spotlight's Applications mode:
// every application KService knows that is shown in this desktop, sorted by
// name, filtered by a search text and a category.
class AppsModel : public QAbstractListModel
{
    Q_OBJECT
    // Case-insensitive match on name, generic name and keywords.
    Q_PROPERTY(QString filterText READ filterText WRITE setFilterText NOTIFY filterChanged)
    // One of the ids in categories, or empty for all.
    Q_PROPERTY(QString filterCategory READ filterCategory WRITE setFilterCategory NOTIFY filterChanged)
    // Categories that have at least one application: [{ id, name }].
    Q_PROPERTY(QVariantList categories READ categories NOTIFY categoriesChanged)
    Q_PROPERTY(int count READ rowCount NOTIFY countChanged)
    // Changes whenever the icon theme changes, so bindings that use
    // iconUrl() look the icons up again.
    Q_PROPERTY(int iconTheme READ iconTheme NOTIFY iconThemeChanged)

public:
    // The name shown for an application, without a "KDE " prefix.
    Q_INVOKABLE static QString displayName(const QString &name);
    // The names @DISTRO_NAME@ gives applications (ADR-0159), from
    // /usr/share/@DISTRO_ID@/app-names: the short name of the dock, the
    // launcher and Spotlight, and the full name of About pages and menus.
    // desktopId with or without ".desktop"; fallback is the application's
    // own name, used (without a "KDE " prefix) when it is not listed.
    Q_INVOKABLE static QString appName(const QString &desktopId, const QString &fallback);
    Q_INVOKABLE static QString fullAppName(const QString &desktopId, const QString &fallback);
    // The icon @DISTRO_NAME@ draws for an application whose own icon is KDE
    // artwork (app-names "Icon", ADR-0162), else fallback.
    Q_INVOKABLE static QString appIcon(const QString &desktopId, const QString &fallback);

    enum Roles {
        NameRole = Qt::UserRole + 1,
        IconNameRole,
        DesktopIdRole,
        GenericNameRole,
        CategoryRole,
    };
    Q_ENUM(Roles)

    explicit AppsModel(QObject *parent = nullptr);

    int rowCount(const QModelIndex &parent = QModelIndex()) const override;
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;

    QString filterText() const;
    void setFilterText(const QString &text);
    QString filterCategory() const;
    void setFilterCategory(const QString &category);
    QVariantList categories() const;

    // Starts an application by desktop file id (for example "org.kde.dolphin.desktop"),
    // on the graphics card GpuChoice picks for it (ADR-0313).
    // Also takes a dock launcher's url ("applications:org.kde.dolphin.desktop").
    // False when there is no such application.
    Q_INVOKABLE bool launch(const QString &desktopId);
    // The same on the dedicated graphics card, whatever the choice for the
    // application: the "Run with dedicated graphics" menu item.
    Q_INVOKABLE bool launchOnDedicatedGpu(const QString &desktopId);
    // True on a computer with a dedicated graphics card to start
    // applications on: the menu item shows only then.
    Q_INVOKABLE bool hasDedicatedGpu() const;
    // Name and icon of an application, for rows built from other ids such as
    // the dock's pinned launchers: { name, iconName, desktopId }.
    Q_INVOKABLE QVariantMap application(const QString &desktopId) const;

    // The file of an icon of the current theme for a size in logical
    // pixels, for a QML Image that loads asynchronously: decoding then runs
    // on Qt's image thread, never on the shell's main thread (ADR-0172).
    // Absolute paths are returned as they are; an icon the theme lacks
    // gives the theme's generic application icon.
    Q_INVOKABLE QUrl iconUrl(const QString &name, int size) const;
    // The same for a name, a path or a QIcon of the theme (KRunner results
    // carry QIcons); an empty url for an icon without a file.
    Q_INVOKABLE QUrl iconUrlFor(const QVariant &icon, int size) const;
    // The application's original icon (hicolor, where packages and
    // Flatpak install it, or pixmaps) for a size; empty when it has none.
    Q_INVOKABLE QUrl originalIconUrl(const QVariant &icon, int size) const;
    int iconTheme() const;

    // Whether the launcher shows this application (Spotlight hides the
    // rest the same way).
    Q_INVOKABLE bool isShown(const QString &desktopId) const;
    // The desktop file id of a KRunner result's URL: applications:<id> or
    // the file of a desktop entry in an applications directory (the
    // services runner); empty for anything else.
    Q_INVOKABLE static QString desktopIdForUrl(const QUrl &url);

    // Every application shown, sorted by name: { name, iconName, desktopId }.
    QVariantList allApplications() const;

    // The pinned applications of the taskbar layout's App menu, as desktop
    // ids with ".desktop": the dock's pins in their order (TasksModel
    // launcher URLs, the browser slot as the default browser), then the
    // system's own applications and the common ones that are installed;
    // nothing is added by itself when an application is installed. Only
    // applications the launcher shows, at most count.
    Q_INVOKABLE QStringList appMenuApps(const QStringList &launchers, int count) const;

Q_SIGNALS:
    void filterChanged();
    // The installed applications changed (allApplications()).
    void applicationsChanged();
    void categoriesChanged();
    void countChanged();
    void iconThemeChanged();

private:
    static QString storageIdOf(const QString &desktopId);
    bool startApplication(const QString &desktopId, const GpuChoice::Environment &gpu);
    mutable QHash<QPair<QString, int>, QUrl> m_iconUrls;
    int m_iconTheme = 0;

    struct App {
        QString name;
        QString genericName;
        QString iconName;
        QString desktopId;
        QString category;
        QStringList keywords;
    };

    void load();
    void applyFilter();

    QList<App> m_all;
    QList<int> m_visible;
    QString m_filterText;
    QString m_filterCategory;
};
