/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <QList>
#include <QObject>
#include <QVariantList>

class QAction;

// The menus of the applications' status icons (ADR-0355). The menus come
// from the item's DBusMenu, imported as QMenu by the tray host. This turns
// them into rows (text, icon, shortcut, checked, enabled, children) that
// TrayMenuPopup.qml draws with the same rows as every other menu of the
// shell; the menu itself is never shown by Qt Widgets.
class TrayMenus : public QObject
{
    Q_OBJECT
    // Changes whenever a prepared menu gains or loses items, so an open
    // popup asks for its rows again.
    Q_PROPERTY(int revision READ revision NOTIFY revisionChanged)

public:
    explicit TrayMenus(QObject *parent = nullptr);

    // The rows of the menu of an action; submenus come as children.
    Q_INVOKABLE QVariantList entries(QObject *action);
    // Runs the action behind a row.
    Q_INVOKABLE void trigger(QObject *action);
    int revision() const;

Q_SIGNALS:
    void revisionChanged();

protected:
    bool eventFilter(QObject *watched, QEvent *event) override;

private:
    // Has the menu of an action loaded now (the importer fills a menu when
    // it is about to show) and followed for revision.
    void prepare(QAction *action);
    QVariantList toEntries(const QList<QAction *> &actions, int depth);

    int m_revision = 0;
};
