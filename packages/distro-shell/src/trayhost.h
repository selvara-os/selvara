/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <QAbstractListModel>
#include <QDBusArgument>
#include <QHash>
#include <QImage>
#include <QPointer>
#include <QQuickImageProvider>

class QDBusServiceWatcher;

class QMenu;
class QQuickItem;
class TrayItem;

// The status icons of applications (Discord, Steam, Nextcloud...) in the
// top bar: our own StatusNotifierItem host (ADR-0109, ADR-0355). It
// registers with kded's StatusNotifierWatcher, follows the items it lists
// and their signals, and opens an item's DBusMenu as a menu of the bar.
// The screen sharing item of the desktop portal is not an icon of the bar:
// it becomes `screenSharing`, which the Activity Island shows.
class TrayHost : public QAbstractListModel
{
    Q_OBJECT
    Q_PROPERTY(bool screenSharing READ screenSharing NOTIFY screenSharingChanged)
    Q_PROPERTY(int count READ rowCount NOTIFY countChanged)
    // How many of the icons ask for attention.
    Q_PROPERTY(int attention READ attention NOTIFY attentionChanged)

public:
    enum Roles {
        IdRole = Qt::UserRole + 1,
        TitleRole,
        IconRole,
        ToolTipRole,
        StatusRole,
        // Drawn in the bar's colour: a symbolic or one-colour icon.
        MaskRole,
    };
    Q_ENUM(Roles)

    explicit TrayHost(QObject *parent = nullptr);
    ~TrayHost() override;

    int rowCount(const QModelIndex &parent = {}) const override;
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;

    bool screenSharing() const;
    int attention() const;

    // A left click: the application's own action, or its menu when it has
    // only a menu.
    Q_INVOKABLE void activate(int row, QQuickItem *item);
    // A right click: the item's menu below it.
    Q_INVOKABLE void contextMenu(int row, QQuickItem *item);
    Q_INVOKABLE void secondaryActivate(int row, QQuickItem *item);
    Q_INVOKABLE void scroll(int row, int delta, bool horizontal);
    // The screen sharing item's menu (stop sharing), below item.
    Q_INVOKABLE void screenSharingMenu(QQuickItem *item);
    // The menu shown for an item was closed: tells the application.
    Q_INVOKABLE void menuClosed();

    QQuickImageProvider *imageProvider();
    QImage pixmap(const QString &key) const;

Q_SIGNALS:
    void screenSharingChanged();
    void countChanged();
    void attentionChanged();
    // An item's menu is ready: menuAction's menu holds its rows, to be
    // shown below anchor.
    void menuBuilt(QObject *menuAction, QQuickItem *anchor);

private Q_SLOTS:
    void onRegistered(const QString &address);
    void onUnregistered(const QString &address);

private:
    void registerHost();
    void addItem(const QString &address);
    void removeItem(const QString &address);
    void itemChanged(TrayItem *item);
    void updateScreenSharing();
    QList<TrayItem *> shown() const;
    void popupMenu(TrayItem *item, QQuickItem *anchor);
    QPoint globalPoint(QQuickItem *item) const;

    QString m_hostService;
    QList<TrayItem *> m_items;
    QList<TrayItem *> m_rows;
    bool m_screenSharing = false;
    int m_attention = 0;
    QPointer<QMenu> m_menu;
    QQuickImageProvider *m_provider = nullptr;
    QDBusServiceWatcher *m_owners = nullptr;
};
